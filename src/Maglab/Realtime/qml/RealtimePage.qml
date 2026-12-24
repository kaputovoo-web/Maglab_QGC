pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import QGC
import QGroundControl
import QGroundControl.Controls

/// Compact real-time plot module. It deliberately contains no value/stat cards:
/// the plotted curves are the primary content.
Item {
    id: root

    readonly property color _ink: "#102A43"
    readonly property color _muted: "#536D82"
    readonly property color _line: "#DDE7EF"
    readonly property color _teal: "#087B7B"
    readonly property real _gap: 12
    readonly property real _pad: 14
    readonly property real _radius: 11
    readonly property var sensor: SimpleTest

    readonly property int displayMode: sensor.surveyMode
    property double clearThrough: 0
    property real scrollOffset: 0
    property int windowSeconds: 20
    property bool removeMean: false
    property bool liveFollow: true
    property var _scalarSeries: ({})
    property var _vectorSeries: ({})

    readonly property var colorsX: [ "#296EC7", "#DA802A", "#00877C" ]
    readonly property var colorsY: colorsX
    readonly property var colorsZ: colorsX


    property double _lastDrawnSample: -1
    Component.onCompleted: if (visible) refreshSeries()
    onVisibleChanged: {
        if (!visible) refreshTimer.stop()
        else if (_lastDrawnSample !== sensor.sampleCount) refreshSeries()
    }

    Connections {
        target: root.sensor
        function onSurveyModeChanged() {
            root._lastDrawnSample = -1
            if (root.visible) root.refreshSeries()
        }
        function onDataUpdated() {
            if (root.visible && root.liveFollow && !refreshTimer.running) refreshTimer.start()
        }
    }

    Timer {
        id: refreshTimer
        interval: 220
        repeat: false
        onTriggered: root.refreshSeries()
    }

    function refreshSeries() {
        if (!root.visible || !root.liveFollow) return
        _lastDrawnSample = sensor.sampleCount
        // The scalar layout also needs the raw fluxgate XYZ row, while the
        // vector layout uses the same cached series for its three panels.
        if (root.displayMode === 0)
            root._scalarSeries = root.sensor.magSeries(root.windowSeconds, root.removeMean, root.clearThrough)
        root._vectorSeries = root.sensor.magVectorSeries(root.windowSeconds, root.removeMean, root.clearThrough)
    }

    function clearPlots() {
        clearThrough = sensor.sampleCount
        _lastDrawnSample = clearThrough
        refreshTimer.stop()
        _scalarSeries = ({})
        _vectorSeries = ({})
    }

    component PlotPanel: Rectangle {
        id: panel
        property string title
        property var lines: []
        property var timestamps: root._vectorSeries.time || []
        Layout.fillWidth: true
        Layout.preferredWidth: 180
        Layout.preferredHeight: Math.max(164, Math.floor((root.height - 84) / 3))
        radius: root._radius
        color: "#FFFFFF"
        border.width: 1
        border.color: root._line

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: root._pad * 0.8
            spacing: root._gap * 0.35

            RowLayout {
                Layout.fillWidth: true
                spacing: root._gap * 0.5
                Rectangle {
                    Layout.preferredWidth: 4
                    Layout.preferredHeight: 16
                    radius: 2
                    color: panel.lines[0]?.color ?? root._teal
                }
                Text {
                    font.family: "Times New Roman"
                    text: panel.title
                    color: root._ink
                    font.pixelSize: 15
                    font.weight: Font.DemiBold
                }
                Item { Layout.fillWidth: true }
                Text {
                    font.family: "Times New Roman"
                    readonly property var series: panel.lines[0]?.values ?? []
                    text: series.length && Number.isFinite(series[series.length - 1])
                          ? Number(series[series.length - 1]).toFixed(2) : "—"
                    color: panel.lines[0]?.color ?? root._ink
                    font.pixelSize: 17
                    font.weight: Font.DemiBold
                }
                Text { font.family: "Times New Roman"; text: "nT"; color: root._muted; font.pixelSize: 12 }
            }

            MagPlot {
                Layout.fillWidth: true
                Layout.fillHeight: true
                series: panel.lines
                times: panel.timestamps
                epochMs: true
            }
        }
    }

    Flickable {
        anchors.fill: parent
        contentHeight: content.implicitHeight
        ScrollBar.vertical: ScrollBar {}
        clip: true
        onContentYChanged: root.scrollOffset = contentY

        ColumnLayout {
            id: content
            width: parent.width - 6
            spacing: root._gap

            GridLayout {
                Layout.fillWidth: true
                columns: root.width < 620 ? 1 : 2
                rowSpacing: 8
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    MagUi.Action {
                        objectName: "clearRealtime"
                        text: qsTr("清屏")
                        onClicked: root.clearPlots()
                    }
                    Text {
                        visible: !(root.displayMode ? root._vectorSeries.s1x : root._scalarSeries.s1)?.length
                        text: qsTr("等待采样")
                        color: root._muted
                        Layout.leftMargin: 8
                        font.pixelSize: 13
                    }
                    Item { Layout.fillWidth: true }
                }
                RowLayout {
                    Layout.alignment: root.width < 620 ? Qt.AlignLeft : Qt.AlignRight
                    spacing: 6
                    Repeater {
                        model: [5, 20, 100]
                        MagUi.Action {
                            required property int modelData
                            text: modelData + " s"
                            font.family: "Times New Roman"
                            primary: root.windowSeconds === modelData
                            onClicked: {
                                root.windowSeconds = modelData
                                root.refreshSeries()
                            }
                        }
                    }
                    Text { Layout.leftMargin: 10; text: qsTr("去均值"); color: root._muted; font.pixelSize: 14 }
                    MagUi.Toggle {
                        checked: root.removeMean
                        onToggled: {
                            root.removeMean = checked
                            root.refreshSeries()
                        }
                    }
                }
            }

            GridLayout {
                Layout.fillWidth: true
                visible: root.displayMode === 0
                columns: root.width < 650 ? 1 : 2
                rowSpacing: root._gap
                columnSpacing: root._gap
                PlotPanel {
                    Layout.fillWidth: true
                    title: "S1"
                    timestamps: root._scalarSeries.time || []
                    lines: [ { name: "S1", color: root.colorsX[0], values: root._scalarSeries.s1 || [] } ]
                }
                PlotPanel {
                    Layout.fillWidth: true
                    title: "S2"
                    timestamps: root._scalarSeries.time || []
                    lines: [ { name: "S2", color: root.colorsX[1], values: root._scalarSeries.s2 || [] } ]
                }
                PlotPanel {
                    Layout.fillWidth: true
                    Layout.columnSpan: parent.columns
                    title: "S1 − S2"
                    timestamps: root._scalarSeries.time || []
                    lines: [ { name: "Δ", color: root.colorsX[2], values: root._scalarSeries.diff || [] } ]
                }
                GridLayout {
                    Layout.fillWidth: true
                    Layout.columnSpan: parent.columns
                    columns: root.width < 820 ? 1 : 3
                    columnSpacing: root._gap
                    rowSpacing: root._gap
                    PlotPanel {
                        title: "磁通门 MX"
                        lines: [ { name: "MX", color: root.colorsX[0], values: root._vectorSeries.s1x || [] } ]
                    }
                    PlotPanel {
                        title: "磁通门 MY"
                        lines: [ { name: "MY", color: root.colorsY[1], values: root._vectorSeries.s1y || [] } ]
                    }
                    PlotPanel {
                        title: "磁通门 MZ"
                        lines: [ { name: "MZ", color: root.colorsZ[2], values: root._vectorSeries.s1z || [] } ]
                    }
                }
            }

            // Vector: the X/Y/Z plots of one gate are side by side, not
            // overlaid in one canvas. Each row is one gate and each column is
            // one axis, so the time axis stays aligned across the row.
            GridLayout {
                Layout.fillWidth: true
                visible: root.displayMode === 1
                columns: root.width < 820 ? 1 : 3
                columnSpacing: root._gap
                rowSpacing: root._gap
                PlotPanel {
                    title: "S1 · X"
                    lines: [ { name: "X", color: root.colorsX[0], values: root._vectorSeries.s1x || [] } ]
                }
                PlotPanel {
                    title: "S1 · Y"
                    lines: [ { name: "Y", color: root.colorsY[1], values: root._vectorSeries.s1y || [] } ]
                }
                PlotPanel {
                    title: "S1 · Z"
                    lines: [ { name: "Z", color: root.colorsZ[2], values: root._vectorSeries.s1z || [] } ]
                }
                PlotPanel {
                    title: "S2 · X"
                    lines: [ { name: "X", color: root.colorsX[0], values: root._vectorSeries.s2x || [] } ]
                }
                PlotPanel {
                    title: "S2 · Y"
                    lines: [ { name: "Y", color: root.colorsY[1], values: root._vectorSeries.s2y || [] } ]
                }
                PlotPanel {
                    title: "S2 · Z"
                    lines: [ { name: "Z", color: root.colorsZ[2], values: root._vectorSeries.s2z || [] } ]
                }
                PlotPanel {
                    title: "S1−S2 · X"
                    lines: [ { name: "ΔX", color: root.colorsX[0], values: root._vectorSeries.dx || [] } ]
                }
                PlotPanel {
                    title: "S1−S2 · Y"
                    lines: [ { name: "ΔY", color: root.colorsY[1], values: root._vectorSeries.dy || [] } ]
                }
                PlotPanel {
                    title: "S1−S2 · Z"
                    lines: [ { name: "ΔZ", color: root.colorsZ[2], values: root._vectorSeries.dz || [] } ]
                }
            }

        }
    }
}
