/****************************************************************************
 *
 * (c) 2009-2020 QGROUNDCONTROL PROJECT <http://www.qgroundcontrol.org>
 *
 * QGroundControl is licensed according to the terms in the file
 * COPYING.md in the root of the source code directory.
 *
 ****************************************************************************/

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtLocation
import QtPositioning

import QGC
import QGroundControl
import QGroundControl.Controls

Item {
    id: root

    function magColor(bandIndex, bandCount) {
        const count = bandCount || 32
        const t = (bandIndex + 0.5) / count
        const stops = [[0.051, 0.278, 0.631], [0.337, 0.706, 0.914],
                       [0.0, 0.620, 0.451], [1.0, 0.757, 0.027],
                       [0.827, 0.184, 0.184]]
        const scaled = Math.max(0, Math.min(0.999999, t)) * (stops.length - 1)
        const i = Math.min(stops.length - 2, Math.floor(scaled))
        const f = scaled - i
        return Qt.rgba(stops[i][0] + (stops[i + 1][0] - stops[i][0]) * f,
                       stops[i][1] + (stops[i + 1][1] - stops[i][1]) * f,
                       stops[i][2] + (stops[i + 1][2] - stops[i][2]) * f, 1.0)
    }
    anchors.fill: parent

    property var mapControl: null
    property var _attachedMap: null
    property real topInset: 0
    property real bottomOffset: 0
    property real bottomCenterInset: 0
    property bool pipMode: false
    property bool panelOpen: false
    property bool showTrajectory: true
    property var layerList: []
    property int activeLayerIndex: -1
    property int nextNumber: 1
    readonly property var activeLayerData: layerList[activeLayerIndex] || null
    readonly property var magneticMapController: activeLayerData ? activeLayerData.controller : defaults
    readonly property bool overlayEnabled: !!activeLayerData && activeLayerData.shown
    readonly property real edgeMargin: ScreenTools.defaultFontPixelHeight * 0.75
    readonly property bool compactLayout: root.width < ScreenTools.defaultFontPixelWidth * 58
    readonly property real panelMaximumWidth: ScreenTools.defaultFontPixelWidth * 44

    MagneticMapController { id: defaults }
    QGCPalette { id: qgcPal; colorGroupEnabled: true }

    function loadLayer(file) {
        const layer = layerComponent.createObject(root, {name: "Mag#" + _padLayerNumber(nextNumber++)})
        if (!layer) return
        layer.controller.dataMode = magneticMapController.dataMode
        layer.controller.removeMean = magneticMapController.removeMean
        layerList = layerList.concat([layer])
        activeLayerIndex = layerList.length - 1
        if (_attachedMap) _attachedMap.addMapItem(layer)
        layer.controller.loadFile(file, 256)
    }

    function _removeLayer(index) {
        const layer = layerList[index]
        if (!layer) return
        const selected = activeLayerData
        layer.detach(_attachedMap)
        layerList = layerList.filter(item => item !== layer)
        activeLayerIndex = selected === layer ? Math.min(index, layerList.length - 1) : layerList.indexOf(selected)
        layer.controller.clear()
        layer.destroy()
    }

    function locateOverlay(zoom = true) {
        if (!mapControl || !magneticMapController.hasMap) return
        const nw = magneticMapController.northWest
        const se = magneticMapController.southEast
        mapControl.center = QtPositioning.coordinate((nw.latitude + se.latitude) / 2, (nw.longitude + se.longitude) / 2)
        if (zoom) mapControl.zoomLevel = 18
    }

    onMapControlChanged: {
        for (const layer of layerList) layer.detach(_attachedMap)
        _attachedMap = mapControl
        if (!_attachedMap) return
        for (const layer of layerList) {
            _attachedMap.addMapItem(layer)
            layer.updateBounds()
        }
    }
    Component.onDestruction: {
        for (const layer of layerList) {
            layer.detach(_attachedMap)
            layer.destroy()
        }
    }

    Component {
        id: mapDashComponent
        MapPolyline {
            line.color: "#E53935"
            line.width: 1.5
            opacity: 0.95
            z: Math.min(QGroundControl.zOrderWaypointLines, QGroundControl.zOrderTrajectoryLines) + 2
        }
    }

    Component {
        id: mapRegionLabelComponent
        MapQuickItem {
            property string layerName: ""
            anchorPoint.x: 0
            anchorPoint.y: sourceItem.height + 5
            zoomLevel: root.mapControl ? root.mapControl.zoomLevel : 16
            z: QGroundControl.zOrderTopMost + 2
            sourceItem: Text {
                text: layerName
                color: "#E53935"
                font.bold: true
                font.family: "Times New Roman"
                font.pixelSize: 14
                style: Text.Outline
                styleColor: "#FFFFFF"
                leftPadding: 2
                topPadding: 2
            }
        }
    }

    function _interpolateCoordinate(a, b, t) {
        return QtPositioning.coordinate(a.latitude + (b.latitude - a.latitude) * t,
                                        a.longitude + (b.longitude - a.longitude) * t)
    }

    function _padLayerNumber(value) {
        return value < 10 ? "0" + value : String(value)
    }

    function _buildRegionForBounds(nw, se, name, items) {
        const ne = QtPositioning.coordinate(nw.latitude, se.longitude)
        const sw = QtPositioning.coordinate(se.latitude, nw.longitude)
        const corners = [nw, ne, se, sw, nw]
        const dashes = 14
        for (var edge = 0; edge < 4; ++edge) {
            for (var dash = 0; dash < dashes; dash += 2) {
                const t0 = dash / dashes
                const t1 = Math.min(1, (dash + 1) / dashes)
                const line = mapDashComponent.createObject(root)
                if (!line) continue
                line.path = [_interpolateCoordinate(corners[edge], corners[edge + 1], t0),
                             _interpolateCoordinate(corners[edge], corners[edge + 1], t1)]
                _attachedMap.addMapItem(line)
                items.push(line)
            }
        }
        const label = mapRegionLabelComponent.createObject(root)
        if (label) {
            label.layerName = name
            label.coordinate = nw
            _attachedMap.addMapItem(label)
            items.push(label)
        }
    }

    function mercatorY(latitude) {
        return (1 - Math.log(Math.tan(Math.PI / 4 + latitude * Math.PI / 360)) / Math.PI) / 2
    }

    Component {
        id: layerComponent
        MapQuickItem {
            id: rasterLayer
            required property string name
            property bool shown: true
            property var borders: []
            property MagneticMapController controller: MagneticMapController {
                onMapChanged: {
                    rasterLayer.updateBounds()
                    if (rasterLayer === root.activeLayerData && rasterLayer.shown) root.locateOverlay()
                }
            }

            function clearBounds(map) {
                for (const item of borders) {
                    if (map) map.removeMapItem(item)
                    item.destroy()
                }
                borders = []
            }
            function detach(map) {
                clearBounds(map)
                if (map) map.removeMapItem(rasterLayer)
            }
            function updateBounds() {
                clearBounds(root._attachedMap)
                if (!root._attachedMap || !controller.hasMap || !shown || root.pipMode) return
                root._buildRegionForBounds(controller.northWest, controller.southEast, name, borders)
            }
            onShownChanged: updateBounds()
            coordinate: controller.northWest
            zoomLevel: 16
            visible: shown && controller.hasMap && !root.pipMode
            opacity: 0.85
            z: Math.min(QGroundControl.zOrderWaypointLines, QGroundControl.zOrderTrajectoryLines)
               - (root.activeLayerData === rasterLayer ? 1 : 2)
            sourceItem: Image {
                width: rasterLayer.controller.hasMap ? 256 * Math.pow(2, 16) *
                      (rasterLayer.controller.southEast.longitude - rasterLayer.controller.northWest.longitude) / 360 : 0
                height: rasterLayer.controller.hasMap ? 256 * Math.pow(2, 16) *
                      (root.mercatorY(rasterLayer.controller.southEast.latitude) - root.mercatorY(rasterLayer.controller.northWest.latitude)) : 0
                source: rasterLayer.controller.imageUrl
                fillMode: Image.Stretch
                smooth: true
                mipmap: true
                asynchronous: true
                cache: false
            }
        }
    }
    onPipModeChanged: {
        for (const layer of layerList) layer.updateBounds()
    }

    Rectangle {
        id: launcher
        z: QGroundControl.zOrderTopMost + 10
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.leftMargin: root.edgeMargin
        anchors.bottomMargin: root.bottomOffset + root.edgeMargin
        width: ScreenTools.defaultFontPixelHeight * 2.35
        height: width
        radius: width / 2
        color: Qt.rgba(qgcPal.window.r, qgcPal.window.g, qgcPal.window.b, 0.86)
        border.width: 1.2
        border.color: magneticMapController.hasMap && root.overlayEnabled
                      ? "#2E86DE"
                      : Qt.rgba(qgcPal.text.r, qgcPal.text.g, qgcPal.text.b, 0.42)
        visible: !root.pipMode

        Canvas {
            anchors.centerIn: parent
            width: parent.width * 0.58
            height: width
            onPaint: {
                const ctx = getContext("2d")
                const active = magneticMapController.hasMap && root.overlayEnabled
                const ink = active ? "#2E86DE" : qgcPal.text
                ctx.clearRect(0, 0, width, height)
                ctx.strokeStyle = ink
                ctx.fillStyle = ink
                ctx.lineWidth = 1.8
                ctx.lineCap = "round"
                // Minimal magnetic-map glyph: a map tile with two field lines.
                const left = width * 0.14, right = width * 0.86
                const top = height * 0.18, bottom = height * 0.82
                ctx.beginPath()
                ctx.moveTo(left, top + height * 0.10)
                ctx.lineTo(right, top)
                ctx.lineTo(right, bottom - height * 0.10)
                ctx.lineTo(left, bottom)
                ctx.closePath()
                ctx.stroke()
                ctx.beginPath()
                ctx.moveTo(left + width * 0.18, height * 0.42)
                ctx.bezierCurveTo(width * 0.34, height * 0.28,
                                  width * 0.50, height * 0.58,
                                  width * 0.66, height * 0.42)
                ctx.bezierCurveTo(width * 0.73, height * 0.35,
                                  width * 0.78, height * 0.36,
                                  width * 0.84, height * 0.34)
                ctx.stroke()
                ctx.beginPath()
                ctx.arc(width * 0.30, height * 0.67, width * 0.055, 0, Math.PI * 2)
                ctx.fill()
            }
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
        }

        MouseArea {
            anchors.fill: parent
            onClicked: root.panelOpen = !root.panelOpen
        }
    }

    Rectangle {
        id: panel
        z: QGroundControl.zOrderTopMost + 11
        anchors.left: launcher.left
        anchors.bottom: launcher.top
        anchors.bottomMargin: ScreenTools.defaultFontPixelHeight * 0.55
        width: Math.max(0, Math.min(root.width - root.edgeMargin * 2, root.panelMaximumWidth))
        height: Math.max(0, Math.min(panelColumn.implicitHeight + root.edgeMargin * 2,
                                   launcher.y - root.topInset - root.edgeMargin * 2))
        radius: ScreenTools.defaultFontPixelHeight * 0.6
        color: Qt.rgba(qgcPal.window.r, qgcPal.window.g, qgcPal.window.b, 0.88)
        border.width: 1
        border.color: Qt.rgba(qgcPal.text.r, qgcPal.text.g, qgcPal.text.b, 0.28)
        visible: root.panelOpen && !root.pipMode

        Flickable {
            anchors.fill: parent
            anchors.margins: root.edgeMargin
            contentWidth: width
            contentHeight: panelColumn.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar {}

        ColumnLayout {
            id: panelColumn
            width: parent.width
            spacing: ScreenTools.defaultFontPixelHeight * 0.45

            RowLayout {
                Layout.fillWidth: true
                QGCLabel {
                    Layout.fillWidth: true
                    text: qsTr("Offline Magnetic Map")
                    font.family: "Times New Roman"
                    font.bold: true
                    font.pointSize: ScreenTools.mediumFontPointSize
                }
                QGCButton {
                    text: qsTr("Done")
                    onClicked: root.panelOpen = false
                }
            }

            QGCLabel {
                Layout.fillWidth: true
                text: magneticMapController.sourceFile.length > 0
                      ? magneticMapController.sourceFile.split(/[\\/]/).pop()
                      : qsTr("Place CSV/TXT data in: %1").arg(magneticMapController.defaultFolder)
                elide: Text.ElideMiddle
                wrapMode: Text.WrapAnywhere
                maximumLineCount: 2
                font.pointSize: ScreenTools.smallFontPointSize
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: ScreenTools.defaultFontPixelWidth * 0.6
                QGCLabel { text: qsTr("磁图图层"); font.pointSize: ScreenTools.smallFontPointSize }
                QGCComboBox {
                    Layout.fillWidth: true
                    model: root.layerList
                    textRole: "name"
                    currentIndex: root.activeLayerIndex
                    displayText: root.activeLayerData ? root.activeLayerData.name : "—"
                    onActivated: (index) => {
                        root.activeLayerIndex = index
                        root.locateOverlay(false)
                    }
                }
                QGCButton {
                    text: qsTr("删除图层")
                    enabled: root.layerList.length > 0
                    onClicked: root._removeLayer(root.activeLayerIndex)
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: ScreenTools.defaultFontPixelWidth * 0.6
                QGCLabel { text: qsTr("数据类型"); font.pointSize: ScreenTools.smallFontPointSize }
                QGCComboBox {
                    Layout.fillWidth: true
                    model: [qsTr("1 号总场"), qsTr("2 号总场"), qsTr("总场差 (1−2)"), qsTr("AMC"), qsTr("ITL-ACNN")]
                    enabled: !magneticMapController.busy
                    currentIndex: magneticMapController.dataMode === "pump1" ? 0 :
                                  magneticMapController.dataMode === "pump2" ? 1 :
                                  magneticMapController.dataMode === "amc" ||
                                  magneticMapController.dataMode === "compensated" ? 3 :
                                  magneticMapController.dataMode === "itlacnn" ? 4 : 2
                    onActivated: (index) => {
                        magneticMapController.dataMode = index === 0 ? "pump1" :
                                                         index === 1 ? "pump2" :
                                                         index === 3 ? "amc" :
                                                        index === 4 ? "itlacnn" : "difference"
                    }
                }
            }

            QGCCheckBox {
                Layout.fillWidth: true
                text: qsTr("去均值")
                enabled: !magneticMapController.busy
                checked: magneticMapController.removeMean
                onClicked: magneticMapController.removeMean = checked
            }

            GridLayout {
                Layout.fillWidth: true
                columns: root.compactLayout ? 2 : 3
                columnSpacing: ScreenTools.defaultFontPixelWidth * 0.6
                rowSpacing: ScreenTools.defaultFontPixelHeight * 0.35
                MagFilePicker {
                    Layout.fillWidth: true
                    text: qsTr("加载数据")
                    id: surveyPicker
                    title: qsTr("MagMap · 选择测量数据")
                    Connections {
                        target: MagLabPaths
                        function onSurveyPathChanged(oldPath, newPath) {
                            if (surveyPicker.model.length) surveyPicker.model = MagLabPaths.surveyFiles()
                        }
                    }
                    enabled: !magneticMapController.busy
                    allowImport: true
                    onRefreshRequested: model = MagLabPaths.surveyFiles()
                    onImportRequested: sourceDialog.openForLoad()
                    onActivated: index => root.loadLayer(model[index].path)
                }
                QGCButton {
                    Layout.fillWidth: true
                    text: root.overlayEnabled ? qsTr("Hide") : qsTr("Show")
                    enabled: root.activeLayerData !== null
                    onClicked: root.activeLayerData.shown = !root.overlayEnabled
                }
                QGCButton {
                    Layout.fillWidth: true
                    text: qsTr("定位")
                    enabled: magneticMapController.hasMap
                    onClicked: {
                        root.locateOverlay()
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: ScreenTools.defaultFontPixelWidth
                QGCLabel { text: qsTr("Opacity") }
                Slider {
                    Layout.fillWidth: true
                    from: 0.15
                    to: 0.85
                    stepSize: 0.05
                    enabled: !!root.activeLayerData
                    value: root.activeLayerData ? root.activeLayerData.opacity : 0.85
                    onMoved: if (root.activeLayerData) root.activeLayerData.opacity = value
                }
                QGCLabel { text: Math.round((root.activeLayerData ? root.activeLayerData.opacity : 0.85) * 100) + "%" }
            }

            QGCCheckBox {
                Layout.fillWidth: true
                text: qsTr("显示轨迹")
                checked: root.showTrajectory
                onClicked: root.showTrajectory = checked
            }

            QGCLabel {
                Layout.fillWidth: true
                visible: root.activeLayerData !== null
                text: qsTr("%1 samples  |  value %2 to %3")
                      .arg(root.activeLayerData ? root.magneticMapController.sampleCount : 0)
                      .arg(root.activeLayerData ? root.magneticMapController.minimumValue.toFixed(2) : "—")
                      .arg(root.activeLayerData ? root.magneticMapController.maximumValue.toFixed(2) : "—")
                font.pointSize: ScreenTools.smallFontPointSize
            }

            QGCLabel {
                Layout.fillWidth: true
                visible: magneticMapController.errorString.length > 0
                text: magneticMapController.errorString
                color: qgcPal.warningText
                wrapMode: Text.WordWrap
            }

            BusyIndicator {
                Layout.alignment: Qt.AlignHCenter
                running: magneticMapController.busy
                visible: running
            }
        }
        }
    }

    Column {
        id: magneticLegend
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        // Lower the legend by another 2.2 default font heights. The map
        // scale remains above the very bottom edge and is not covered.
        anchors.bottomMargin: Math.max(0, root.bottomCenterInset
                                       - ScreenTools.defaultFontPixelHeight * 3.8)
        width: Math.min(root.width - 24, 270)
        spacing: 2
        visible: root.magneticMapController.hasMap && root.overlayEnabled && !root.pipMode
        z: QGroundControl.zOrderTopMost
        QGCLabel {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: "B (nT)"
            color: "#FFFFFF"
            style: Text.Outline
            styleColor: "#90000000"
            font.family: "Times New Roman"
            font.bold: true
            font.pixelSize: 12
        }
        Row {
            width: parent.width
            height: 8
            Repeater {
                model: MagSurveySettings.magMapLevels
                Rectangle {
                    width: parent.width / MagSurveySettings.magMapLevels
                    height: 8
                    color: root.magColor(index, MagSurveySettings.magMapLevels)
                }
            }
        }
        Row {
            width: parent.width
            Repeater {
                model: 5
                QGCLabel {
                    width: parent.width / 5
                    horizontalAlignment: index === 0 ? Text.AlignLeft :
                                         index === 4 ? Text.AlignRight : Text.AlignHCenter
                    text: root.activeLayerData
                          ? (root.magneticMapController.minimumValue +
                             (root.magneticMapController.maximumValue - root.magneticMapController.minimumValue) * index / 4).toFixed(2)
                          : "—"
                    color: "#FFFFFF"
                    style: Text.Outline
                    styleColor: "#90000000"
                    font.pixelSize: 9
                }
            }
        }
    }

    MouseArea {
        anchors.fill: magneticLegend
        cursorShape: Qt.ArrowCursor
        enabled: magneticLegend.visible
        onClicked: root.locateOverlay(false)
    }

    QGCFileDialog {
        id: sourceDialog
        title: qsTr("Select magnetic survey data")
        folder: MagLabPaths.surveyDirForMode(MagSurveySettings.mode) || MagLabPaths.rootDir()
        nameFilters: [ qsTr("磁测数据 (*.csv *.txt)"), qsTr("所有文件 (*)") ]
        onAcceptedForLoad: (file) => {
            root.loadLayer(file)
            close()
        }
    }
}
