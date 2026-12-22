pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import QGC
import QGroundControl
import QGroundControl.Controls

Rectangle {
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
    color: "transparent"

    readonly property color _navy: "#0B2239"
    readonly property color _cyan: "#00A6B8"
    readonly property color _text: "#132B45"
    readonly property color _muted: "#607086"
    readonly property color _border: "#DCE5EE"
    readonly property color _ok: "#1E9E6A"
    readonly property color _warn: "#D97706"
    readonly property color _error: "#D64545"
    readonly property color _surface: "#FFFFFF"
    readonly property color _hairline: "#DDE7EF"
    readonly property color _chartGrid: "#D8DDE3"

    readonly property real _margin: 12
    readonly property real _cardPad: 14
    readonly property real _radius: 11
    readonly property bool _narrow: width < 520
    readonly property var sensor: SimpleTest

    property int module: 0              // 0 realtime, 1 magnetic map, 2 data storage
    readonly property int displayMode: sensor.surveyMode
    property bool showVectorTotal: true
    property bool showVectorDiff: true
    property real scrollOffset: 0
    property int windowSeconds: 20
    property bool removeMean: false
    property bool autoScale: true
    property bool liveFollow: true
    property bool showS1: true
    property bool showS2: true
    property bool showDiff: true
    property real _lockedMin: -1
    property real _lockedMax: 1
    property var _frozenSeries: null
    property var _liveSeries: null
    property var savedFiles: []
    property var assets: []
    property int category: 0
    property var previewAsset: null
    function refreshAssets() {
        if (!category) refreshSavedFiles()
        else assets = MagLabPaths.imageFiles(["", "photos", "magmap", "photo-overlays"][category])
    }
    property string importError: ""
    property string historyPath: ""
    property var historyData: ({})
    property int historyColumn: 1
    property bool historyRemoveMean: false

    property real _nowMs: Date.now()
    readonly property bool sensorOnline: sensor.lastSampleMs > 0 && (_nowMs - sensor.lastSampleMs) < 3000
    readonly property string lastUpdateText: sensor.lastSampleMs > 0
                                              ? Qt.formatDateTime(new Date(sensor.lastSampleMs), "HH:mm:ss")
                                              : "—"

    QGCPalette { id: qgcPal; colorGroupEnabled: true }
    Handle { id: generator }

    Component.onCompleted: {
        root.refreshSavedFiles()
    }
    onModuleChanged: {
        scroller.contentY = 0
        if (root.module === 2) {
            root.refreshSavedFiles()
            if (root.category) root.refreshAssets()
        }
    }
    Connections {
        target: root.sensor
        function onSurveyModeChanged() { root.refreshSavedFiles() }
        function onSaveFlagChanged() {
            if (!root.sensor.saveFlag) root.refreshSavedFiles()
        }
    }

    function loadHistory() {
        if (root.historyPath === "") return
        root.historyData = root.sensor.surveyFileSeries(root.historyPath,
                                                        root.historyColumn,
                                                        root.historyRemoveMean)
        historyChart.requestPaint()
    }
    function openHistory(path) {
        root.historyPath = path
        root.historyColumn = 1
        root.historyRemoveMean = false
        root.loadHistory()
        historyDialog.open()
    }

    function refreshSavedFiles() {
        root.savedFiles = MagLabPaths.surveyFiles()
        if (!root.savedFiles.some(f => f.path === root.historyPath)) root.historyPath = ""
    }

    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: {
            root._nowMs = Date.now()
            if (!root.liveFollow) {
                chart.requestPaint()
            } else if (root._liveSeries === null) {
                root.refreshLiveSeries()
            }
        }
    }

    // Coalesce incoming UDP samples into at most ~5 chart repaints per second.
    // The C++ series is cached by sample revision, and the Canvas never calls
    // back into C++ from onPaint.
    Timer {
        id: chartRefreshTimer
        interval: 180
        repeat: false
        onTriggered: root.refreshLiveSeries()
    }

    Connections {
        target: root.sensor
        function onDataUpdated() {
            if (root.visible && root.liveFollow && !chartRefreshTimer.running) {
                chartRefreshTimer.start()
            }
        }
    }

    function valueText(value) {
        return isFinite(value) ? Number(value).toFixed(3) : "—"
    }

    function rangeText(value) {
        if (!isFinite(value)) return "—"
        return Math.abs(value) >= 1000 ? Number(value).toFixed(0) : Number(value).toFixed(1)
    }

    function clock(seconds) {
        var s = Math.max(0, Math.floor(seconds))
        var m = Math.floor(s / 60)
        var r = s % 60
        return (m < 10 ? "0" : "") + m + ":" + (r < 10 ? "0" : "") + r
    }

    function refreshLiveSeries() {
        if (!root.liveFollow) return
        root._liveSeries = root.sensor.magSeries(root.windowSeconds, root.removeMean)
        chart.requestPaint()
    }

    function captureFrozen() {
        root._frozenSeries = root.sensor.magSeries(root.windowSeconds, root.removeMean)
    }

    function setWindow(seconds) {
        root.windowSeconds = seconds
        if (root.liveFollow) root.refreshLiveSeries()
        else {
            root.captureFrozen()
            chart.requestPaint()
        }
    }

    function setMean(enabled) {
        root.removeMean = enabled
        if (root.liveFollow) root.refreshLiveSeries()
        else {
            root.captureFrozen()
            chart.requestPaint()
        }
    }

    function setFollow(enabled) {
        root.liveFollow = enabled
        if (enabled) root.refreshLiveSeries()
        else root.captureFrozen()
        chart.requestPaint()
    }

    function importPath(path) {
        var clean = String(path)
        try { clean = decodeURIComponent(clean) } catch (e) { }
        clean = clean.replace(/^file:\/\//, "")
        if (!/\.(csv|txt)$/i.test(clean)) {
            root.importError = qsTr("请选择 .csv 或 .txt 测量数据文件")
            return
        }
        root.importError = ""
        generator.selectSource(clean)
    }

    component Card: Rectangle {
        id: card
        default property alias content: cardColumn.data
        Layout.fillWidth: true
        implicitHeight: cardColumn.implicitHeight + root._cardPad * 2
        color: root._surface
        radius: root._radius
        border.width: 1
        border.color: root._hairline
        ColumnLayout {
            id: cardColumn
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: root._cardPad
            spacing: root._margin
        }
    }

    component SectionTitle: RowLayout {
        id: section
        property string title
        property string hint: ""
        Layout.fillWidth: true
        spacing: root._margin
        MagUi.SectionLabel {
            text: section.title
            elide: Text.ElideRight
        }
        Item { Layout.fillWidth: true }
        MagUi.FieldLabel {
            visible: section.hint !== ""
            text: section.hint
            elide: Text.ElideRight
        }
    }

    component ValueTile: Rectangle {
        id: tile
        property string label
        property string channel
        property real value
        property color accent
        Layout.fillWidth: true
        implicitHeight: tileColumn.implicitHeight + root._cardPad * 1.35
        radius: root._radius
        color: root._surface
        border.width: 1
        border.color: root._hairline
        ColumnLayout {
            id: tileColumn
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: root._cardPad
            spacing: root._margin * 0.35
            RowLayout {
                spacing: root._margin * 0.5
                Rectangle {
                    Layout.preferredWidth: 7
                    Layout.preferredHeight: 7
                    radius: 3.5
                    color: tile.accent
                }
                MagUi.FieldLabel {
                    Layout.fillWidth: true
                    text: tile.label
                    color: root._muted
                    elide: Text.ElideRight
                }
                MagUi.FieldLabel {
                    text: tile.channel
                    color: tile.accent
                    font.bold: true
                }
            }
            RowLayout {
                spacing: root._margin * 0.4
                QGCLabel {
                    text: root.valueText(tile.value)
                    color: root._navy
                    font.bold: true
                    font.pointSize: ScreenTools.largeFontPointSize * 1.45
                }
                MagUi.FieldLabel {
                    text: "nT"
                    color: root._muted
                }
                Item { Layout.fillWidth: true }
                MagUi.FieldLabel {
                    text: qsTr("更新 %1").arg(root.lastUpdateText)
                    color: root._muted
                }
            }
        }
    }

    component AxisTile: Rectangle {
        id: axisTile
        Layout.fillWidth: true
        implicitHeight: axisColumn.implicitHeight + root._cardPad * 1.25
        radius: root._radius
        color: "#FFFFFF"
        border.width: 1
        border.color: root._border
        ColumnLayout {
            id: axisColumn
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: root._cardPad
            spacing: root._margin * 0.2
            RowLayout {
                Layout.fillWidth: true
                MagUi.FieldLabel {
                    Layout.fillWidth: true
                    text: qsTr("三轴磁通门")
                    color: root._muted
                }
                MagUi.FieldLabel {
                    text: "XYZ"
                    color: root._cyan
                    font.bold: true
                }
            }
            Repeater {
                model: [
                    { label: "X", value: root.sensor.axisX },
                    { label: "Y", value: root.sensor.axisY },
                    { label: "Z", value: root.sensor.axisZ }
                ]
                RowLayout {
                    id: axisRow
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: root._margin * 0.3
                    MagUi.FieldLabel {
                        text: axisRow.modelData.label
                        color: root._muted
                    }
                    MagUi.FieldLabel {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignRight
                        text: root.valueText(axisRow.modelData.value) + " nT"
                        color: root._navy
                        font.bold: true
                    }
                }
            }
        }
    }

    component LegendChip: Item {
        id: chip
        property string label
        property color swatch
        property bool active: true
        signal toggled()
        Layout.preferredWidth: chipRow.implicitWidth
        Layout.preferredHeight: chipRow.implicitHeight
        RowLayout {
            id: chipRow
            anchors.fill: parent
            spacing: root._margin * 0.4
            Rectangle {
                Layout.preferredWidth: 9
                Layout.preferredHeight: 9
                radius: 4.5
                color: chip.swatch
                opacity: chip.active ? 1 : 0.25
            }
            MagUi.FieldLabel {
                text: chip.label
                color: chip.active ? root._text : root._muted
                opacity: chip.active ? 1 : 0.5
            }
        }
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: chip.toggled()
        }
    }

    Flickable {
        id: scroller
        ScrollBar.vertical: ScrollBar {}
        anchors.fill: parent
        contentHeight: mainColumn.implicitHeight
        onContentYChanged: root.scrollOffset = contentY
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        ColumnLayout {
            id: mainColumn
            width: parent.width
            spacing: root._margin

            RowLayout {
                Layout.fillWidth: true
                visible: root.module === 0
                spacing: root._margin * 0.8

                Item {
                    implicitWidth: ScreenTools.defaultFontPixelWidth * 0.75
                    implicitHeight: implicitWidth
                    Rectangle {
                        anchors.centerIn: parent
                        width: ScreenTools.defaultFontPixelHeight * 0.62
                        height: width
                        radius: width / 2
                        color: root.sensorOnline ? root._ok : root._warn
                        SequentialAnimation on opacity {
                            running: root.sensorOnline
                            loops: Animation.Infinite
                            NumberAnimation { from: 1; to: 0.38; duration: 850; easing.type: Easing.InOutSine }
                            NumberAnimation { from: 0.38; to: 1; duration: 850; easing.type: Easing.InOutSine }
                        }
                    }
                }

                ColumnLayout {
                    spacing: 1
                    MagUi.SectionLabel {
                        text: qsTr("实时磁测")
                        color: root._navy
                        font.bold: true
                        font.pixelSize: 18
                    }
                    MagUi.FieldLabel {
                        text: root.sensorOnline
                              ? qsTr("LIVE · 最近更新 %1").arg(root.lastUpdateText)
                              : qsTr("PAUSED · 等待传感器数据")
                        color: root.sensorOnline ? root._ok : root._muted
                    }
                }

                Item { Layout.fillWidth: true }

            }

            GridLayout {
                Layout.fillWidth: true
                visible: root.module === 0 && root.displayMode === 0
                columns: root._narrow ? 1 : 4
                columnSpacing: root._margin
                rowSpacing: root._margin

                ValueTile {
                    label: qsTr("光泵 1")
                    channel: "CH1"
                    value: root.sensor.scalar1
                    accent: "#E29A2D"
                }
                ValueTile {
                    label: qsTr("光泵 2")
                    channel: "CH2"
                    value: root.sensor.scalar2
                    accent: "#2C8FBF"
                }
                ValueTile {
                    label: qsTr("差分")
                    channel: "Δ"
                    value: root.sensor.scalar1 - root.sensor.scalar2
                    accent: "#2F9E7A"
                }
                AxisTile { visible: root.displayMode === 0 }
            }

            Card {
                visible: root.module === 0 && root.displayMode === 1
                SectionTitle {
                    title: qsTr("矢量分量")
                    hint: qsTr("Vector")
                }
                GridLayout {
                    Layout.fillWidth: true
                    // Keep label/value pairs together. A 3-column grid splits
                    // pairs across rows and makes the vector readings look
                    // corrupted on narrow Android layouts.
                    columns: root._narrow ? 2 : 6
                    columnSpacing: root._margin
                    rowSpacing: root._margin * 0.6
                    QGCLabel { text: qsTr("FG1 X"); color: root._muted }
                    QGCLabel { text: root.valueText(root.sensor.fg1x) + " nT"; font.bold: true }
                    QGCLabel { text: qsTr("FG1 Y"); color: root._muted }
                    QGCLabel { text: root.valueText(root.sensor.fg1y) + " nT"; font.bold: true }
                    QGCLabel { text: qsTr("FG1 Z"); color: root._muted }
                    QGCLabel { text: root.valueText(root.sensor.fg1z) + " nT"; font.bold: true }
                    QGCLabel { text: qsTr("FG2 X"); color: root._muted }
                    QGCLabel { text: root.valueText(root.sensor.fg2x) + " nT"; font.bold: true }
                    QGCLabel { text: qsTr("FG2 Y"); color: root._muted }
                    QGCLabel { text: root.valueText(root.sensor.fg2y) + " nT"; font.bold: true }
                    QGCLabel { text: qsTr("FG2 Z"); color: root._muted }
                    QGCLabel { text: root.valueText(root.sensor.fg2z) + " nT"; font.bold: true }
                }
            }

            Card {
                visible: root.module === 0 && root.displayMode === 1
                SectionTitle {
                    title: qsTr("总场与差分")
                    hint: qsTr("可单独显示")
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: root._margin * 0.7
                    RowLayout {
                        spacing: root._margin * 0.35
                        MagUi.FieldLabel { text: qsTr("显示总场"); color: root._muted }
                        Switch { checked: root.showVectorTotal; onToggled: root.showVectorTotal = checked }
                    }
                    RowLayout {
                        spacing: root._margin * 0.35
                        MagUi.FieldLabel { text: qsTr("显示差分"); color: root._muted }
                        Switch { checked: root.showVectorDiff; onToggled: root.showVectorDiff = checked }
                    }
                    Item { Layout.fillWidth: true }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: root._margin
                    ValueTile {
                        visible: root.showVectorTotal
                        label: qsTr("FG1 总场")
                        channel: "S1"
                        value: root.sensor.scalar1
                        accent: "#E29A2D"
                    }
                    ValueTile {
                        visible: root.showVectorTotal
                        label: qsTr("FG2 总场")
                        channel: "S2"
                        value: root.sensor.scalar2
                        accent: "#2C8FBF"
                    }
                    ValueTile {
                        visible: root.showVectorDiff
                        label: qsTr("总场差分")
                        channel: "Δ"
                        value: root.sensor.scalar1 - root.sensor.scalar2
                        accent: "#2F9E7A"
                    }
                }
            }

            Card {
                visible: root.module === 0
                SectionTitle {
                    title: qsTr("实时曲线")
                    hint: qsTr("采样 %1 · %2").arg(root.sensor.sampleCount).arg(root.sensorOnline ? qsTr("实时") : qsTr("已暂停"))
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: root._margin * 1.2

                    RowLayout {
                        spacing: root._margin * 0.35
                        MagUi.FieldLabel {
                            text: qsTr("时间窗")
                            color: root._muted
                        }
                        Repeater {
                            model: [5, 20, 100]
                            QGCButton {
                                required property int modelData
                                text: modelData + "s"
                                primary: root.windowSeconds === modelData
                                onClicked: root.setWindow(modelData)
                            }
                        }
                    }

                    RowLayout {
                        spacing: root._margin * 0.5
                        MagUi.FieldLabel {
                            text: qsTr("去均值")
                            color: root._muted
                        }
                        Switch {
                            checked: root.removeMean
                            onCheckedChanged: root.setMean(checked)
                        }
                    }

                    RowLayout {
                        spacing: root._margin * 0.5
                        MagUi.FieldLabel {
                            text: qsTr("自动缩放")
                            color: root._muted
                        }
                        Switch {
                            checked: root.autoScale
                            onCheckedChanged: {
                                root.autoScale = checked
                                chart.requestPaint()
                            }
                        }
                    }

                    QGCButton {
                        text: root.liveFollow ? qsTr("实时跟随") : qsTr("已暂停")
                        primary: root.liveFollow
                        onClicked: root.setFollow(!root.liveFollow)
                    }
                    QGCButton {
                        text: qsTr("适配")
                        onClicked: {
                            root.autoScale = true
                            root.setFollow(true)
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: root._margin * 1.2
                    LegendChip {
                        label: "S1"
                        swatch: "#E29A2D"
                        active: root.showS1
                        onToggled: { root.showS1 = !root.showS1; chart.requestPaint() }
                    }
                    LegendChip {
                        label: "S2"
                        swatch: "#2C8FBF"
                        active: root.showS2
                        onToggled: { root.showS2 = !root.showS2; chart.requestPaint() }
                    }
                    LegendChip {
                        label: "S1 − S2"
                        swatch: "#2F9E7A"
                        active: root.showDiff
                        onToggled: { root.showDiff = !root.showDiff; chart.requestPaint() }
                    }
                    Item { Layout.fillWidth: true }
                    MagUi.FieldLabel {
                        text: root.removeMean ? qsTr("窗口均值已移除") : qsTr("原始读数")
                        color: root._muted
                    }
                }

                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.max(root._narrow ? 170 : 220, Math.min(340, width * 0.42))

                    Canvas {
                        id: chart
                        anchors.fill: parent
                        property real hoverX: -1

                        onWidthChanged: requestPaint()
                        onHeightChanged: requestPaint()
                        onPaint: {
                            var ctx = getContext("2d")
                            ctx.clearRect(0, 0, width, height)
                            ctx.fillStyle = root._surface
                            ctx.fillRect(0, 0, width, height)

                            var w = width
                            var h = height
                            var left = 44
                            var right = 10
                            var top = 10
                            var bottom = 22
                            var plotW = Math.max(1, w - left - right)
                            var plotH = Math.max(1, h - top - bottom)

                            var series = root.liveFollow ? (root._liveSeries || {})
                                                         : (root._frozenSeries || {})
                            var s1 = series.s1 || []
                            var s2 = series.s2 || []
                            var diff = series.diff || []
                            var n = Math.min(s1.length, s2.length, diff.length)

                            ctx.strokeStyle = root._chartGrid
                            ctx.lineWidth = 0.6
                            ctx.fillStyle = root._navy
                            ctx.font = "bold 12px 'Times New Roman'"
                            for (var g = 0; g <= 4; ++g) {
                                var gy = top + plotH * g / 4
                                ctx.beginPath()
                                ctx.moveTo(left, gy)
                                ctx.lineTo(left + plotW, gy)
                                ctx.stroke()
                            }
                            for (var v = 0; v <= 4; ++v) {
                                var gx = left + plotW * v / 4
                                ctx.beginPath()
                                ctx.moveTo(gx, top)
                                ctx.lineTo(gx, top + plotH)
                                ctx.stroke()
                            }

                            if (n < 2) {
                                ctx.fillStyle = root._muted
                                ctx.font = "bold 13px 'Times New Roman'"
                                ctx.textAlign = "center"
                                ctx.fillText(root.sensorOnline ? qsTr("等待新的采样数据…")
                                                               : qsTr("传感器未连接，等待 UDP %1 数据").arg(MagSurveySettings.localPort), w / 2, h / 2 - 4)
                                ctx.font = "bold 11px 'Times New Roman'"
                                ctx.fillText(qsTr("连接后曲线会自动开始"), w / 2, h / 2 + 16)
                                ctx.textAlign = "left"
                                return
                            }

                            var minV = Infinity
                            var maxV = -Infinity
                            for (var i = 0; i < n; ++i) {
                                if (root.showS1) { minV = Math.min(minV, s1[i]); maxV = Math.max(maxV, s1[i]) }
                                if (root.showS2) { minV = Math.min(minV, s2[i]); maxV = Math.max(maxV, s2[i]) }
                                if (root.showDiff) { minV = Math.min(minV, diff[i]); maxV = Math.max(maxV, diff[i]) }
                            }
                            if (!isFinite(minV) || !isFinite(maxV)) {
                                minV = -1
                                maxV = 1
                            }
                            if (root.removeMean) {
                                var span = Math.max(Math.abs(minV), Math.abs(maxV), 0.001)
                                minV = -span
                                maxV = span
                            }
                            if (maxV - minV < 0.001) {
                                minV -= 0.5
                                maxV += 0.5
                            }
                            var pad = (maxV - minV) * 0.1
                            minV -= pad
                            maxV += pad

                            if (root.autoScale) {
                                root._lockedMin = minV
                                root._lockedMax = maxV
                            } else {
                                minV = root._lockedMin
                                maxV = root._lockedMax
                                if (maxV - minV < 0.001) {
                                    minV -= 0.5
                                    maxV += 0.5
                                }
                            }

                            function yFor(value) {
                                return top + plotH * (1 - (value - minV) / (maxV - minV))
                            }

                            ctx.strokeStyle = root._muted
                            ctx.fillStyle = root._muted
                            ctx.font = "bold 10px 'Times New Roman'"
                            ctx.textAlign = "right"
                            for (var yl = 0; yl <= 4; ++yl) {
                                var yv = maxV - (maxV - minV) * yl / 4
                                ctx.fillText(root.rangeText(yv), left - 6, top + plotH * yl / 4 + 3)
                            }
                            ctx.textAlign = "left"
                            ctx.fillText("-" + root.windowSeconds + "s", left, h - 5)
                            ctx.textAlign = "center"
                            ctx.fillText("-" + Math.round(root.windowSeconds / 2) + "s", left + plotW / 2, h - 5)
                            ctx.textAlign = "right"
                            ctx.fillText("0s", left + plotW, h - 5)

                            if (root.removeMean) {
                                ctx.strokeStyle = "#C9D5E2"
                                ctx.beginPath()
                                ctx.moveTo(left, yFor(0))
                                ctx.lineTo(left + plotW, yFor(0))
                                ctx.stroke()
                            }

                            function drawLine(values, color) {
                                ctx.strokeStyle = color
                                ctx.lineWidth = 2.2
                                ctx.lineJoin = "round"
                                ctx.beginPath()
                                for (var p = 0; p < n; ++p) {
                                    var px = left + plotW * p / (n - 1)
                                    var py = yFor(values[p])
                                    if (p === 0) ctx.moveTo(px, py)
                                    else ctx.lineTo(px, py)
                                }
                                ctx.stroke()
                            }
                            if (root.showS2) drawLine(s2, "#B64B3A")
                            if (root.showDiff) drawLine(diff, "#3E8A6B")
                            if (root.showS1) drawLine(s1, "#2F5D8C")

                            if (chart.hoverX >= left && chart.hoverX <= left + plotW) {
                                var idx = Math.round((chart.hoverX - left) / plotW * (n - 1))
                                idx = Math.max(0, Math.min(n - 1, idx))
                                var hx = left + plotW * idx / (n - 1)
                                ctx.strokeStyle = "#94A6B8"
                                ctx.lineWidth = 1
                                ctx.beginPath()
                                ctx.moveTo(hx, top)
                                ctx.lineTo(hx, top + plotH)
                                ctx.stroke()
                                var dots = []
                                if (root.showS1) dots.push({ v: s1[idx], c: "#E29A2D" })
                                if (root.showS2) dots.push({ v: s2[idx], c: "#2C8FBF" })
                                if (root.showDiff) dots.push({ v: diff[idx], c: "#2F9E7A" })
                                for (var d = 0; d < dots.length; ++d) {
                                    ctx.fillStyle = dots[d].c
                                    ctx.beginPath()
                                    ctx.arc(hx, yFor(dots[d].v), 2.5, 0, Math.PI * 2)
                                    ctx.fill()
                                }
                                var lines = [
                                    "S1  " + root.valueText(s1[idx]) + " nT",
                                    "S2  " + root.valueText(s2[idx]) + " nT",
                                    "Δ   " + root.valueText(diff[idx]) + " nT"
                                ]
                                ctx.font = "bold 11px 'Times New Roman'"
                                var boxW = 142
                                var boxH = 54
                                var boxX = Math.min(Math.max(hx + 8, left), left + plotW - boxW)
                                var boxY = top + 4
                                ctx.fillStyle = "rgba(255,255,255,0.94)"
                                ctx.strokeStyle = "#C9D5E2"
                                ctx.fillRect(boxX, boxY, boxW, boxH)
                                ctx.strokeRect(boxX, boxY, boxW, boxH)
                                ctx.fillStyle = root._text
                                ctx.textAlign = "left"
                                for (var t = 0; t < lines.length; ++t) {
                                    ctx.fillText(lines[t], boxX + 8, boxY + 16 + t * 15)
                                }
                            }
                        }
                    }

                    Timer {
                        id: hoverRefresh
                        interval: 30
                        repeat: false
                        onTriggered: chart.requestPaint()
                    }

                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.NoButton
                        cursorShape: Qt.CrossCursor
                        onPositionChanged: function(mouse) {
                            chart.hoverX = mouse.x
                            if (!hoverRefresh.running) hoverRefresh.start()
                        }
                        onExited: {
                            chart.hoverX = -1
                            chart.requestPaint()
                        }
                    }
                }

                MagUi.FieldLabel {
                    Layout.fillWidth: true
                    text: root.liveFollow ? qsTr("拖动查看各时刻读数 · 数据更新时自动跟随最新采样")
                                         : qsTr("已暂停：当前显示暂停时的窗口数据")
                    color: root._muted
                    elide: Text.ElideRight
                }
            }

            Card {
                visible: root.module === 2
                RowLayout {
                    Layout.fillWidth: true
                    spacing: root._margin * 1.2
                    Rectangle {
                        Layout.preferredWidth: 10
                        Layout.preferredHeight: 10
                        radius: 5
                        color: root.sensor.saveFlag ? "#D64545" : "#9AA9B8"
                        SequentialAnimation on opacity {
                            running: root.sensor.saveFlag
                            loops: Animation.Infinite
                            NumberAnimation { from: 1; to: 0.35; duration: 700 }
                            NumberAnimation { from: 0.35; to: 1; duration: 700 }
                        }
                    }
                    QGCLabel {
                        text: root.sensor.saveFlag ? qsTr("录制中") : qsTr("未录制")
                        color: root.sensor.saveFlag ? "#D64545" : root._text
                        font.bold: true
                    }
                    Item { Layout.fillWidth: true }
                    QGCLabel {
                        text: root.clock(root.sensor.recordingElapsedSeconds)
                        color: root._navy
                        font.bold: true
                        font.pixelSize: 23
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: root._margin
                    QGCLabel {
                        text: qsTr("采样 %1").arg(root.sensor.sampleCount)
                        color: root._muted
                        font.pixelSize: 13
                    }
                    QGCLabel {
                        Layout.fillWidth: true
                        text: root.sensor.recordingDirectory || qsTr("存储不可用")
                        color: root._muted
                        font.pixelSize: 13
                        elide: Text.ElideMiddle
                    }
                    MagUi.Action {
                        text: root.sensor.saveFlag ? qsTr("停止录制") : qsTr("开始录制")
                        primary: !root.sensor.saveFlag
                        danger: root.sensor.saveFlag
                        onClicked: {
                            if (root.sensor.saveFlag) {
                                stopRecordingDialog.open()
                            } else {
                                root.sensor.saveStart()
                            }
                        }
                    }
                }
                QGCLabel {
                    Layout.fillWidth: true
                    visible: root.sensor.errorString.length > 0
                    text: root.sensor.errorString
                    color: root._error
                    wrapMode: Text.WordWrap
                    font.pixelSize: 13
                }
            }

            Card {
                visible: root.module === 2
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 5
                    Repeater {
                        model: [qsTr("数据"), qsTr("照片"), qsTr("磁图"), qsTr("叠加")]
                        MagUi.Action {
                            required property int index
                            required property string modelData
                            primary: root.category === index
                            horizontalPadding: root.width < 520 ? 7 : 13
                            text: modelData
                            onClicked: {
                                root.category = index
                                root.refreshAssets()
                                storage.reset(MagSurveySettings.mode)
                            }
                        }
                    }
                    Item { Layout.fillWidth: true }
                    MagUi.Action { text: qsTr("刷新"); horizontalPadding: 8; onClicked: root.refreshAssets() }
                }
                MagFileBrowser {
                    id: storage
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.max(310, root.height - 216)
                    files: root.category ? root.assets : root.savedFiles
                    images: root.category !== 0
                    selectedPath: images ? root.previewAsset?.path || "" : root.historyPath
                    onPicked: file => {
                        if (!images) root.openHistory(file.path)
                        else { root.previewAsset = file; imageViewer.open() }
                    }
                }
                MagUi.Caption {
                    Layout.fillWidth: true
                    elide: Text.ElideMiddle
                    text: storage.selectedPath || (root.category === 0 ? root.sensor.recordingDirectory : "")
                }
                Popup {
                    id: imageViewer
                    parent: Overlay.overlay
                    anchors.centerIn: parent
                    modal: true
                    width: (parent?.width || 800) * 0.9
                    height: (parent?.height || 600) * 0.88
                    background: Rectangle { color: "white"; radius: 12 }
                    contentItem: ColumnLayout {
                        RowLayout {
                            MagUi.Heading { text: root.previewAsset?.name || "" }
                            MagUi.Action { text: qsTr("关闭"); onClicked: imageViewer.close() }
                        }
                        Image {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            asynchronous: true
                            fillMode: Image.PreserveAspectFit
                            sourceSize.width: 1920
                            source: imageViewer.visible ? root.previewAsset?.url || "" : ""
                        }
                        MagUi.Caption { Layout.fillWidth: true; text: root.previewAsset?.path || ""; wrapMode: Text.WrapAnywhere }
                    }
                }
            }

            Card {
                id: importCard
                visible: root.module === 1
                GridLayout {
                    Layout.fillWidth: true
                    columns: root.width < 890 ? 1 : 3
                    rowSpacing: 10
                    columnSpacing: 16
                    RowLayout {
                        Layout.fillWidth: true
                        MagFilePicker {
                            text: qsTr("选择数据")
                            enabled: !generator.busy
                            implicitWidth: 100
                            model: root.savedFiles
                            currentIndex: root.savedFiles.findIndex(f => f.path === generator.magmapPath)
                            allowImport: true
                            onRefreshRequested: root.refreshSavedFiles()
                            onImportRequested: csvDialog.openForLoad()
                            onActivated: index => { root.importError = ""; generator.selectSource(root.savedFiles[index].path) }
                        }
                        QGCLabel {
                            Layout.fillWidth: true
                            text: generator.sourceInfo.name || qsTr("或拖入 TXT / CSV")
                            elide: Text.ElideMiddle
                            color: root._text
                            font.pixelSize: 14
                        }
                        MagUi.Check {
                            id: showRows
                            visible: !!generator.sourceInfo.lines?.length
                            text: qsTr("预览数据")
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: root.width < 890
                        spacing: root._margin
                        QGCLabel { text: qsTr("数据类型"); color: root._muted }
                        MagUi.Choice {
                            Layout.preferredWidth: root.width < 490 ? 128 : 180
                            model: [qsTr("光泵1"), qsTr("光泵2"), qsTr("光泵1-光泵2"), qsTr("AMC"), qsTr("ITL-ACNN")]
                            currentIndex: generator.dataMode === "pump1" ? 0 :
                                          generator.dataMode === "pump2" ? 1 :
                                          generator.dataMode === "compensated" || generator.dataMode === "amc" ? 3 :
                                          generator.dataMode === "itlacnn" ? 4 : 2
                            onActivated: (index) => {
                                generator.dataMode = index === 0 ? "pump1" :
                                                     index === 1 ? "pump2" :
                                                     index === 3 ? "amc" :
                                                     index === 4 ? "itlacnn" : "difference"
                                if (generator.magmapPath !== "" && !generator.busy)
                                    generator.generate()
                            }
                        }
                        Item { Layout.fillWidth: root.width < 890 }
                        MagUi.Check {
                            text: qsTr("去均值")
                            checked: generator.removeMean
                            onClicked: {
                                generator.removeMean = checked
                                if (generator.magmapPath !== "" && !generator.busy)
                                    generator.generate()
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: root.width < 890
                        spacing: root._margin
                        MagUi.Action {
                            Layout.fillWidth: root.width < 890
                            text: generator.busy ? qsTr("正在生成磁图…") : qsTr("生成磁图")
                            primary: true
                            enabled: generator.magmapPath !== "" && !generator.busy
                            onClicked: generator.generate()
                        }
                        MagUi.Action {
                            text: qsTr("取消")
                            visible: generator.busy
                            onClicked: generator.cancelGeneration()
                        }
                    }
                }
                QGCLabel {
                    Layout.fillWidth: true
                    visible: showRows.checked && !!(generator.sourceInfo && generator.sourceInfo.name)
                    text: qsTr("%1 · %2 · 修改于 %3")
                        .arg(generator.sourceInfo.size || "—")
                        .arg(generator.sourceInfo.path || "")
                        .arg(generator.sourceInfo.modified || "—")
                    color: root._muted
                    font.pixelSize: 13
                    elide: Text.ElideMiddle
                }

                Rectangle {
                    Layout.fillWidth: true
                    visible: showRows.checked && !!(generator.sourceInfo && generator.sourceInfo.lines && generator.sourceInfo.lines.length > 0)
                    implicitHeight: previewColumn.implicitHeight + root._margin * 2
                    radius: 6
                    color: "#F7F9FB"
                    border.width: 1
                    border.color: root._border
                    ColumnLayout {
                        id: previewColumn
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.margins: root._margin
                        spacing: 2
                        QGCLabel {
                            text: qsTr("数据预览")
                            color: root._muted
                            font.pixelSize: 13
                        }
                        Repeater {
                            model: generator.sourceInfo && generator.sourceInfo.lines ? generator.sourceInfo.lines : []
                            QGCLabel {
                                required property string modelData
                                Layout.fillWidth: true
                                text: modelData
                                color: root._text
                                font.family: ScreenTools.normalFontFamily
                                font.pixelSize: 13
                                elide: Text.ElideRight
                            }
                        }
                    }
                }

                BusyIndicator {
                    Layout.alignment: Qt.AlignHCenter
                    running: generator.busy
                    visible: running
                }
                QGCLabel {
                    Layout.fillWidth: true
                    visible: (generator.errorString || generator.progressText) !== ""
                    wrapMode: Text.WordWrap
                    text: generator.errorString || generator.progressText
                    color: generator.errorString !== "" ? root._error : root._muted
                    font.pixelSize: 13
                }
                QGCLabel {
                    Layout.fillWidth: true
                    visible: root.importError !== ""
                    text: root.importError
                    color: root._error
                    font.pixelSize: 13
                }
            }

            Card {
                visible: root.module === 1
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.max(280, root.height - (root.width < 890 ? 225 : 152))
                    color: "#F7FAFC"
                    radius: 8
                    visible: generator.magmapFilePath === ""
                    Column {
                        anchors.centerIn: parent
                        spacing: 12
                        Canvas {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 78
                            height: 58
                            onPaint: {
                                const ctx = getContext("2d")
                                ctx.strokeStyle = "#64A3A5"
                                ctx.lineWidth = 1.6
                                for (let i=0; i<4; ++i) {
                                    ctx.beginPath()
                                    for (let k=0; k<=80; ++k) {
                                        const t = k*Math.PI/40
                                        const r = 6 + i*6 + (1+i*0.85)*Math.sin(3*t+0.6)
                                        const x = width/2 + 1.28*r*Math.cos(t)
                                        const y = height/2 + 0.9*r*Math.sin(t)
                                        if (!k) ctx.moveTo(x,y)
                                        else ctx.lineTo(x,y)
                                    }
                                    ctx.closePath()
                                    ctx.stroke()
                                }
                            }
                        }
                        QGCLabel {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: generator.busy ? qsTr("生成中…") : qsTr("磁图预览")
                            font.pixelSize: 15
                            color: root._muted
                        }
                    }
                }
                Item {
                    id: mapPreview
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.max(310, root.height - (root.width < 890 ? 225 : 152))
                    visible: generator.magmapFilePath !== ""
                    clip: true
                    property var clickInfo: ({})
                    readonly property real bottomAxis: 68
                    readonly property real sideMargin: width < 500 ? 72 : 98
                    // The axes and hit area must follow the painted image, excluding letterboxing.
                    Image {
                        id: mapImage
                        readonly property real scaleToFit: Math.min((mapPreview.width - 2 * mapPreview.sideMargin) / Math.max(1, implicitWidth),
                                                                  (mapPreview.height - mapPreview.bottomAxis - 32) / Math.max(1, implicitHeight))
                        width: Math.max(1, implicitWidth * scaleToFit)
                        height: Math.max(1, implicitHeight * scaleToFit)
                        x: (mapPreview.width - width) / 2
                        y: 32 + (mapPreview.height - mapPreview.bottomAxis - 32 - height) / 2
                        fillMode: Image.PreserveAspectFit
                        onSourceChanged: mapPreview.clickInfo = ({})
                        asynchronous: true
                        cache: false
                        sourceSize.width: 1024
                        sourceSize.height: 1024
                        source: generator.magmapFilePath !== "" ? ("file://" + generator.magmapFilePath) : ""
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.CrossCursor
                            onClicked: (mouse) => {
                                mapPreview.clickInfo = generator.valueAtNormalized(
                                            Math.max(0, Math.min(1, mouse.x / width)),
                                            Math.max(0, Math.min(1, mouse.y / height)))
                            }
                        }
                    }

                    Rectangle {
                        anchors.fill: mapImage
                        color: "transparent"
                        border.width: 1
                        border.color: "#17324D"
                    }
                    Repeater {
                        model: 5
                        Rectangle {
                            required property int index
                            x: mapImage.x + mapImage.width * index / 4
                            y: mapImage.y + mapImage.height
                            width: 1
                            height: 5
                            color: "#17324D"
                        }
                    }
                    Repeater {
                        model: 5
                        Rectangle {
                            required property int index
                            x: mapImage.x + mapImage.width
                            y: mapImage.y + mapImage.height * index / 4
                            width: 5
                            height: 1
                            color: "#17324D"
                        }
                    }
                    Repeater {
                        model: [0, 0.25, 0.5, 0.75, 1]
                        Text {
                            required property int index
                            required property real modelData
                            x: mapImage.x + mapImage.width * modelData - width / 2
                            y: mapImage.y + mapImage.height + 3
                            text: {
                                var v = generator.mapMinLon + (generator.mapMaxLon - generator.mapMinLon) * modelData
                                return isFinite(v) ? v.toFixed(4) : "—"
                            }
                            color: root._navy
                            font.family: ScreenTools.normalFontFamily
                            font.pixelSize: 14
                            visible: index === 0 || index === 4 || mapImage.width > 340
                        }
                    }
                    Repeater {
                        model: [0, 0.25, 0.5, 0.75, 1]
                        Text {
                            required property int index
                            required property real modelData
                            x: mapImage.x - width - 9
                            y: mapImage.y + mapImage.height * modelData - height / 2
                            text: {
                                var v = generator.mapMaxLat - (generator.mapMaxLat - generator.mapMinLat) * modelData
                                return isFinite(v) ? v.toFixed(4) : "—"
                            }
                            color: root._navy
                            font.family: ScreenTools.normalFontFamily
                            font.pixelSize: 14
                            visible: index === 0 || index === 4 || mapImage.height > 150
                        }
                    }

                    Column {
                        anchors.left: mapImage.right
                        anchors.leftMargin: 12
                        anchors.top: mapImage.top
                        width: 14
                        height: mapImage.height
                        Repeater {
                            model: MagSurveySettings.magMapLevels
                            Rectangle {
                                required property int index
                                width: 14
                                height: mapImage.height / MagSurveySettings.magMapLevels
                                // Vertical bar: high values are at the top.
                                color: root.magColor(MagSurveySettings.magMapLevels - 1 - index,
                                                     MagSurveySettings.magMapLevels)
                            }
                        }
                    }
                    Text {
                        x: mapImage.x + mapImage.width + 12
                        y: mapImage.y - 23
                        text: "B (nT)"
                        color: root._navy
                        font.family: ScreenTools.normalFontFamily
                        font.bold: true
                        font.pixelSize: 14
                    }
                    Repeater {
                        model: 5
                        Text {
                            required property int index
                            x: mapImage.x + mapImage.width + 30
                            y: mapImage.y + mapImage.height * index / 4 - height / 2
                            text: {
                                if (!isFinite(generator.mapMinValue) || !isFinite(generator.mapMaxValue)) return "—"
                                const range = generator.mapMaxValue - generator.mapMinValue
                                return (generator.mapMaxValue - range * index / 4).toFixed(range < 10 ? 2 : 1)
                            }
                            color: root._navy
                            font.family: ScreenTools.normalFontFamily
                            font.pixelSize: 13
                        }
                    }

                    Text {
                        anchors.horizontalCenter: mapImage.horizontalCenter
                        y: mapImage.y + mapImage.height + mapPreview.bottomAxis - 43
                        text: qsTr("经度 (°)")
                        color: root._navy
                        font.family: ScreenTools.normalFontFamily
                        font.bold: true
                        font.pixelSize: 16
                    }
                    Text {
                        visible: mapPreview.width >= 500
                        x: mapImage.x - 80 - width/2
                        anchors.verticalCenter: mapImage.verticalCenter
                        rotation: -90
                        text: qsTr("纬度 (°)")
                        color: root._navy
                        font.family: ScreenTools.normalFontFamily
                        font.bold: true
                        font.pixelSize: 16
                    }
                    Text {
                        anchors.left: mapImage.left
                        anchors.top: mapImage.bottom
                        anchors.topMargin: mapPreview.bottomAxis - 16
                        text: {
                            if (!isFinite(generator.mapMinLon) || !isFinite(generator.mapMaxLon)) return qsTr("比例尺：—")
                            var dx = (generator.mapMaxLon - generator.mapMinLon) * 111.0 *
                                     Math.cos((generator.mapMinLat + generator.mapMaxLat) * Math.PI / 360)
                            var dy = (generator.mapMaxLat - generator.mapMinLat) * 111.0
                            return qsTr("跨度 %1 km × %2 km").arg(Math.abs(dx).toFixed(2)).arg(Math.abs(dy).toFixed(2))
                        }
                        color: root._muted
                        font.family: ScreenTools.normalFontFamily
                        font.pixelSize: 12
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.top: parent.top
                        visible: mapPreview.clickInfo.lon !== undefined
                        text: mapPreview.clickInfo.lon !== undefined
                              ? qsTr("经度 %1  纬度 %2  磁场 %3 nT")
                                .arg(Number(mapPreview.clickInfo.lon).toFixed(6))
                                .arg(Number(mapPreview.clickInfo.lat).toFixed(6))
                                .arg(Number(mapPreview.clickInfo.value).toFixed(2))
                              : ""
                        color: root._text
                        font.family: ScreenTools.normalFontFamily
                        font.pixelSize: 11
                    }
                }

            }
        }
    }

    DropArea {
        parent: root
        visible: root.module === 1
        anchors.fill: parent
        onEntered: (drag) => {
            if (drag.hasUrls) importCard.border.color = root._cyan
        }
        onExited: importCard.border.color = root._border
        onDropped: (drop) => {
            importCard.border.color = root._border
            if (drop.hasUrls && drop.urls.length > 0) {
                root.importPath(drop.urls[0].toString())
            }
        }
    }

    Dialog {
        id: stopRecordingDialog
        parent: Overlay.overlay
        implicitWidth: 360
        width: Math.min(implicitWidth, root.width - 16)
        anchors.centerIn: parent
        title: qsTr("停止录制")
        modal: true
        standardButtons: Dialog.Yes | Dialog.Cancel
        onAccepted: root.sensor.saveStop()
        contentItem: QGCLabel {
            wrapMode: Text.WordWrap
            text: qsTr("停止后当前 CSV 将完成写入并关闭。确认停止录制？")
        }
    }

    Dialog {
        id: historyDialog
        parent: Overlay.overlay
        title: qsTr("历史数据曲线")
        modal: true
        width: Math.min(parent ? parent.width * 0.82 : 900, 980)

        contentItem: ColumnLayout {
            spacing: root._margin
            RowLayout {
                Layout.fillWidth: true
                QGCLabel { text: qsTr("Y 轴") }
                QGCComboBox {
                    id: historyColumnCombo
                    Layout.fillWidth: true
                    model: root.historyData.headers || []
                    currentIndex: root.historyColumn
                    onActivated: (index) => {
                        root.historyColumn = index
                        root.loadHistory()
                    }
                }
                QGCCheckBox {
                    text: qsTr("去均值")
                    checked: root.historyRemoveMean
                    onClicked: {
                        root.historyRemoveMean = checked
                        root.loadHistory()
                    }
                }
            }
            Canvas {
                id: historyChart
                Layout.fillWidth: true
                Layout.preferredHeight: 320
                onPaint: {
                    var ctx = getContext("2d")
                    var w = width, h = height
                    ctx.clearRect(0, 0, w, h)
                    var values = (root.historyData.values || [])
                    var times = (root.historyData.time || [])
                    var left = 52, right = 12, top = 14, bottom = 28
                    var pw = Math.max(1, w - left - right)
                    var ph = Math.max(1, h - top - bottom)
                    if (values.length < 2) {
                        ctx.fillStyle = "#536D82"
                        ctx.font = "bold 13px 'Times New Roman'"
                        ctx.textAlign = "center"
                        ctx.fillText(root.historyData.error || qsTr("无有效数据"), w / 2, h / 2)
                        return
                    }
                    var minV = Infinity, maxV = -Infinity
                    for (var i = 0; i < values.length; ++i) {
                        minV = Math.min(minV, Number(values[i]))
                        maxV = Math.max(maxV, Number(values[i]))
                    }
                    if (maxV - minV < 1e-9) { minV -= 0.5; maxV += 0.5 }
                    var pad = (maxV - minV) * 0.08
                    minV -= pad; maxV += pad
                    ctx.strokeStyle = "#E1E8F0"; ctx.lineWidth = 1
                    for (var g = 0; g <= 4; ++g) {
                        var gy = top + ph * g / 4
                        ctx.beginPath(); ctx.moveTo(left, gy); ctx.lineTo(left + pw, gy); ctx.stroke()
                    }
                    ctx.strokeStyle = "#087B7B"; ctx.lineWidth = 2
                    ctx.lineJoin = "round"
                    ctx.beginPath()
                    for (var p = 0; p < values.length; ++p) {
                        var px = left + pw * p / (values.length - 1)
                        var v = Number(values[p])
                        var py = top + ph * (1 - (v - minV) / (maxV - minV))
                        if (p === 0) ctx.moveTo(px, py); else ctx.lineTo(px, py)
                    }
                    ctx.stroke()
                    ctx.fillStyle = "#334E68"; ctx.font = "bold 12px 'Times New Roman'"
                    ctx.textAlign = "right"
                    ctx.fillText(maxV.toFixed(2), left - 6, top + 12)
                    ctx.fillText(minV.toFixed(2), left - 6, top + ph)
                    ctx.textAlign = "left"
                    ctx.fillText(times.length ? String(times[0]) : "--", left, h - 8)
                    ctx.textAlign = "right"
                    ctx.fillText(times.length ? String(times[times.length - 1]) : "--", left + pw, h - 8)
                    ctx.textAlign = "center"
                    ctx.fillText(qsTr("时间"), left + pw / 2, h - 8)
                }
            }
            MagUi.FieldLabel {
                Layout.fillWidth: true
                text: qsTr("点数：%1    均值：%2").arg(root.historyData.count || 0).arg(root.historyData.mean || 0)
                color: root._muted
            }
        }
        onOpened: historyChart.requestPaint()
    }

    QGCFileDialog {
        id: csvDialog
        title: qsTr("选择测量数据")
        folder: root.sensor.dataDirectory
        nameFilters: [qsTr("测量数据 (*.txt *.csv)")]
        onAcceptedForLoad: (file) => root.importPath(file)
    }
}
