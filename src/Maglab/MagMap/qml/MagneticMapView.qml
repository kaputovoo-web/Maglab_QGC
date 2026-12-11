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
    property bool overlayEnabled: false
    property real overlayOpacity: 1.0
    property bool panelOpen: false
    property bool dragEnabled: false
    property var dragCoordinate: QtPositioning.coordinate()
    property bool showTrajectory: true
    property var _regionItems: []
    property bool _regionBuilt: false
    property var mapLayers: []
    property var currentLayer: null
    property var layerList: []
    property int activeLayerIndex: 0
    readonly property var activeLayerData: activeLayerIndex >= 0 && activeLayerIndex < layerList.length
                                             ? layerList[activeLayerIndex] : null
    property string currentMapName: "Mag#01"
    readonly property real edgeMargin: ScreenTools.defaultFontPixelHeight * 0.75
    readonly property bool compactLayout: root.width < ScreenTools.defaultFontPixelWidth * 58
    readonly property real panelMaximumWidth: ScreenTools.defaultFontPixelWidth * 44

    function _refreshLayerList() {
        var list = []
        if (currentLayer) list.push(currentLayer)
        for (var i = 0; i < mapLayers.length; ++i) list.push(mapLayers[i])
        layerList = list
        if (activeLayerIndex >= layerList.length) activeLayerIndex = Math.max(0, layerList.length - 1)
    }

    function _ensureCurrentLayer() {
        if (!magneticMapController.hasMap) return
        if (!currentLayer) {
            currentLayer = { name: currentMapName, isCurrent: true, regionItems: [] }
        }
        currentLayer.north = magneticMapController.northWest.latitude
        currentLayer.south = magneticMapController.southEast.latitude
        currentLayer.west = magneticMapController.northWest.longitude
        currentLayer.east = magneticMapController.southEast.longitude
        currentLayer.minimumValue = magneticMapController.minimumValue
        currentLayer.maximumValue = magneticMapController.maximumValue
        currentLayer.sampleCount = magneticMapController.sampleCount
        currentLayer.imageUrl = magneticMapController.imageUrl
        _refreshLayerList()
    }

    function _removeLayer(index) {
        if (index < 0 || index >= layerList.length) return
        const isCurrent = layerList[index].isCurrent === true
        if (isCurrent) {
            _clearMapRegion()
            if (_attachedMap) _attachedMap.removeMapItem(magneticRaster)
            currentLayer = null
            magneticMapController.clear()
        } else {
            const snapshotIndex = index - (currentLayer ? 1 : 0)
            const layer = mapLayers[snapshotIndex]
            if (!layer) return
            if (_attachedMap && layer.raster) _attachedMap.removeMapItem(layer.raster)
            if (layer.raster) layer.raster.destroy()
            for (var j = 0; j < layer.regionItems.length; ++j) {
                if (_attachedMap) _attachedMap.removeMapItem(layer.regionItems[j])
                layer.regionItems[j].destroy()
            }
            mapLayers.splice(snapshotIndex, 1)
        }
        _refreshLayerList()
        activeLayerIndex = Math.max(0, Math.min(activeLayerIndex, layerList.length - 1))
        _buildMapRegion()
    }

    function locateOverlay() {
        if (!mapControl || !magneticMapController.hasMap) {
            return
        }
        mapControl.center = QtPositioning.coordinate(
                    (magneticMapController.northWest.latitude + magneticMapController.southEast.latitude) / 2,
                    (magneticMapController.northWest.longitude + magneticMapController.southEast.longitude) / 2)
        dragCoordinate = QtPositioning.coordinate()
        mapControl.zoomLevel = 18
    }


    onMapControlChanged: {
        if (_attachedMap) _attachedMap.removeMapItem(magneticRaster)
        _attachedMap = mapControl
        if (_attachedMap) {
            _attachedMap.addMapItem(magneticRaster)
            for (var i = 0; i < mapLayers.length; ++i) {
                if (mapLayers[i].raster) _attachedMap.addMapItem(mapLayers[i].raster)
                for (var j = 0; j < mapLayers[i].regionItems.length; ++j)
                    _attachedMap.addMapItem(mapLayers[i].regionItems[j])
            }
            _buildMapRegion()
        }
    }
    Component.onDestruction: {
        _clearMapRegion()
        for (var i = 0; i < mapLayers.length; ++i) {
            if (_attachedMap && mapLayers[i].raster) _attachedMap.removeMapItem(mapLayers[i].raster)
            for (var j = 0; j < mapLayers[i].regionItems.length; ++j) {
                if (_attachedMap) _attachedMap.removeMapItem(mapLayers[i].regionItems[j])
                mapLayers[i].regionItems[j].destroy()
            }
            if (mapLayers[i].raster) mapLayers[i].raster.destroy()
        }
        if (_attachedMap) _attachedMap.removeMapItem(magneticRaster)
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
            property string layerName: root.currentMapName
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

    function _clearMapRegion() {
        for (var i = 0; i < _regionItems.length; ++i) {
            if (_attachedMap && _regionItems[i]) _attachedMap.removeMapItem(_regionItems[i])
            if (_regionItems[i]) _regionItems[i].destroy()
        }
        _regionItems = []
        _regionBuilt = false
    }

    function _interpolateCoordinate(a, b, t) {
        return QtPositioning.coordinate(a.latitude + (b.latitude - a.latitude) * t,
                                        a.longitude + (b.longitude - a.longitude) * t)
    }

    function _buildMapRegion() {
        _clearMapRegion()
        if (!_attachedMap || !magneticMapController.hasMap) return
        const nw = magneticMapController.northWest
        const se = magneticMapController.southEast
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
                _regionItems.push(line)
            }
        }
        const label = mapRegionLabelComponent.createObject(root)
        if (label) {
            label.layerName = currentMapName
            label.coordinate = nw
            _attachedMap.addMapItem(label)
            _regionItems.push(label)
        }
        _regionBuilt = true
    }

    Component {
        id: snapshotRasterComponent
        MapQuickItem {
            property url layerImageUrl
            property real northLat
            property real southLat
            property real westLon
            property real eastLon
            coordinate: QtPositioning.coordinate(northLat, westLon)
            anchorPoint.x: 0
            anchorPoint.y: 0
            zoomLevel: 16
            z: Math.min(QGroundControl.zOrderWaypointLines, QGroundControl.zOrderTrajectoryLines) - 1
            sourceItem: Item {
                width: 256 * Math.pow(2, 16) * (eastLon - westLon) / 360
                height: 256 * Math.pow(2, 16) *
                        (root.mercatorY(southLat) - root.mercatorY(northLat))
                Image {
                    anchors.fill: parent
                    source: layerImageUrl
                    fillMode: Image.Stretch
                    smooth: true
                    mipmap: true
                    asynchronous: true
                    cache: false
                }
            }
        }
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

    function _snapshotCurrentMap() {
        if (!magneticMapController.hasMap || !_attachedMap) return
        _ensureCurrentLayer()
        if (!currentLayer) return
        const layer = {
            name: currentLayer.name,
            north: currentLayer.north,
            south: currentLayer.south,
            west: currentLayer.west,
            east: currentLayer.east,
            minimumValue: currentLayer.minimumValue,
            maximumValue: currentLayer.maximumValue,
            sampleCount: currentLayer.sampleCount,
            regionItems: []
        }
        const raster = snapshotRasterComponent.createObject(root)
        if (!raster) return
        raster.layerImageUrl = currentLayer.imageUrl
        raster.northLat = layer.north
        raster.southLat = layer.south
        raster.westLon = layer.west
        raster.eastLon = layer.east
        raster.visible = root.overlayEnabled
        _attachedMap.addMapItem(raster)
        layer.raster = raster
        _buildRegionForBounds(QtPositioning.coordinate(layer.north, layer.west),
                              QtPositioning.coordinate(layer.south, layer.east),
                              layer.name, layer.regionItems)
        mapLayers.push(layer)
        currentLayer = null
        currentMapName = "Mag#" + _padLayerNumber(mapLayers.length + 2)
        _refreshLayerList()
        activeLayerIndex = mapLayers.length // current will be the next layer after load
    }

    MagneticMapController {
        id: magneticMapController
        onMapChanged: {
            root._ensureCurrentLayer()
            root._buildMapRegion()
            if (root.overlayEnabled) root.locateOverlay()
        }
    }
    QGCPalette { id: qgcPal; colorGroupEnabled: true }

    function mercatorY(latitude) {
        return (1 - Math.log(Math.tan(Math.PI / 4 + latitude * Math.PI / 360)) / Math.PI) / 2
    }

    MapQuickItem {
        id: magneticRaster
        coordinate: root.dragCoordinate.isValid ? root.dragCoordinate : magneticMapController.northWest
        anchorPoint.x: 0
        anchorPoint.y: 0
        zoomLevel: 16
        visible: root.overlayEnabled && magneticMapController.hasMap && !root.pipMode
        opacity: root.dragEnabled ? 1.0 : root.overlayOpacity
        // Keep the raster below mission and flown routes using the host version's layer constants.
        z: Math.min(QGroundControl.zOrderWaypointLines, QGroundControl.zOrderTrajectoryLines) - 1

        sourceItem: Item {
            width: magneticMapController.hasMap ? 256 * Math.pow(2, 16)
                   * (magneticMapController.southEast.longitude - magneticMapController.northWest.longitude) / 360 : 0
            height: magneticMapController.hasMap ? 256 * Math.pow(2, 16)
                    * (root.mercatorY(magneticMapController.southEast.latitude)
                       - root.mercatorY(magneticMapController.northWest.latitude)) : 0

            Image {
                anchors.fill: parent
                source: magneticMapController.imageUrl
                fillMode: Image.Stretch
                smooth: true
                mipmap: true
                asynchronous: true
                cache: false
            }

            MouseArea {
                id: dragArea
                anchors.fill: parent
                enabled: root.dragEnabled && root.overlayEnabled
                cursorShape: Qt.ArrowCursor
                property var startCoord
                property var startMapPoint
                onPressed: {
                    if (!root.mapControl) return
                    startMapPoint = root.mapControl.toCoordinate(
                                root.mapControl.mapFromItem(parent, mouse.x, mouse.y), false)
                    startCoord = root.dragCoordinate.isValid
                               ? root.dragCoordinate : magneticMapController.northWest
                }
                onPositionChanged: {
                    if (!pressed || !root.mapControl || !startCoord || !startCoord.isValid) return
                    var current = root.mapControl.toCoordinate(
                                root.mapControl.mapFromItem(parent, mouse.x, mouse.y), false)
                    if (!current || !current.isValid) return
                    root.dragCoordinate = QtPositioning.coordinate(
                                startCoord.latitude + current.latitude - startMapPoint.latitude,
                                startCoord.longitude + current.longitude - startMapPoint.longitude)
                }
            }
        }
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
                    onActivated: (index) => {
                        root.activeLayerIndex = index
                        if (root.activeLayerData) {
                            root.mapControl.center = QtPositioning.coordinate(
                                        (root.activeLayerData.north + root.activeLayerData.south) / 2,
                                        (root.activeLayerData.west + root.activeLayerData.east) / 2)
                        }
                    }
                }
                QGCButton {
                    text: qsTr("删除")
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
                    model: [qsTr("光泵1"), qsTr("光泵2"), qsTr("光泵1-光泵2"), qsTr("AMC")]
                    currentIndex: magneticMapController.dataMode === "pump1" ? 0 :
                                  magneticMapController.dataMode === "pump2" ? 1 :
                                  magneticMapController.dataMode === "amc" ||
                                  magneticMapController.dataMode === "compensated" ? 3 : 2
                    onActivated: (index) => {
                        magneticMapController.dataMode = index === 0 ? "pump1" :
                                                         index === 1 ? "pump2" :
                                                         index === 3 ? "amc" : "difference"
                    }
                }
            }

            QGCCheckBox {
                Layout.fillWidth: true
                text: qsTr("去均值")
                checked: magneticMapController.removeMean
                onClicked: magneticMapController.removeMean = checked
            }

            GridLayout {
                Layout.fillWidth: true
                columns: root.compactLayout ? 2 : 4
                columnSpacing: ScreenTools.defaultFontPixelWidth * 0.6
                rowSpacing: ScreenTools.defaultFontPixelHeight * 0.35
                QGCButton {
                    Layout.fillWidth: true
                    text: qsTr("加载数据")
                    enabled: !magneticMapController.busy
                    onClicked: sourceDialog.openForLoad()
                }
                QGCButton {
                    Layout.fillWidth: true
                    text: root.overlayEnabled ? qsTr("Hide") : qsTr("Show")
                    enabled: root.activeLayerData !== null
                    onClicked: root.overlayEnabled = !root.overlayEnabled
                }
                QGCButton {
                    Layout.fillWidth: true
                    text: qsTr("定位")
                    enabled: magneticMapController.hasMap
                    onClicked: {
                        root.dragCoordinate = QtPositioning.coordinate()
                        root.locateOverlay()
                    }
                }
                QGCButton {
                    Layout.fillWidth: true
                    text: qsTr("清除")
                    enabled: root.layerList.length > 0
                    onClicked: root._removeLayer(root.activeLayerIndex)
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
                    value: root.overlayOpacity
                    onValueChanged: root.overlayOpacity = value
                }
                QGCLabel { text: Math.round(root.overlayOpacity * 100) + "%" }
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
                      .arg(root.activeLayerData ? root.activeLayerData.sampleCount : 0)
                      .arg(root.activeLayerData ? root.activeLayerData.minimumValue.toFixed(2) : "—")
                      .arg(root.activeLayerData ? root.activeLayerData.maximumValue.toFixed(2) : "—")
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
        visible: root.activeLayerData !== null && root.overlayEnabled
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
                          ? (root.activeLayerData.minimumValue +
                             (root.activeLayerData.maximumValue - root.activeLayerData.minimumValue) * index / 4).toFixed(1)
                          : "—"
                    color: "#FFFFFF"
                    style: Text.Outline
                    styleColor: "#90000000"
                    font.pixelSize: 9
                }
            }
        }
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.ArrowCursor
            onClicked: {
                if (!root.mapControl || !root.activeLayerData) return
                root.dragCoordinate = QtPositioning.coordinate()
                root.mapControl.center = QtPositioning.coordinate(
                            (root.activeLayerData.north + root.activeLayerData.south) / 2,
                            (root.activeLayerData.west + root.activeLayerData.east) / 2)
            }
        }
    }

    QGCFileDialog {
        id: sourceDialog
        title: qsTr("Select magnetic survey data")
        folder: MagLabPaths.surveyDirForMode(MagSurveySettings.mode) || MagLabPaths.rootDir()
        nameFilters: [ qsTr("磁测数据 (*.csv *.txt)"), qsTr("所有文件 (*)") ]
        onAcceptedForLoad: (file) => {
            root._snapshotCurrentMap()
            if (magneticMapController.loadFile(file, 256)) {
                root.dragCoordinate = QtPositioning.coordinate()
                root.overlayEnabled = true
                root.locateOverlay()
            }
            close()
        }
    }
}
