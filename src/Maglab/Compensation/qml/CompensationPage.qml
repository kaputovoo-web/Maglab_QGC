import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import QGC
import QGroundControl
import QGroundControl.Controls

Item {
    id: root
    property real scrollOffset: 0
    readonly property color _ink: "#102A43"
    readonly property color _muted: "#627D98"
    readonly property color _line: "#D9E2EC"
    readonly property color _soft: "#F5F8FB"
    readonly property color _teal: "#008C9E"
    readonly property real _gap: ScreenTools.defaultFontPixelWidth * 0.9
    readonly property real _pad: ScreenTools.defaultFontPixelWidth * 1.1
    readonly property real _radius: ScreenTools.defaultFontPixelWidth * 0.9

    readonly property var sensor: SimpleTest
    property var savedFiles: []
    property string historyPath: ""
    property var historyData: ({})
    property int historyColumn: 1
    property bool historyRemoveMean: false

    function refreshFiles() {
        savedFiles = MagLabPaths.surveyFiles()
        if (historyPath === "" && savedFiles.length > 0) historyPath = savedFiles[0].path
    }
    function loadHistory() {
        if (historyPath !== "") historyData = sensor.surveyFileSeries(historyPath, historyColumn, historyRemoveMean)
        historyChart.requestPaint()
    }
    Component.onCompleted: { refreshFiles(); loadHistory() }

    QGCPalette { id: qgcPal; colorGroupEnabled: true }

    component Card: Rectangle {
        id: card
        default property alias content: body.data
        Layout.fillWidth: true
        implicitHeight: body.implicitHeight + root._pad * 2
        color: "#FFFFFF"
        radius: root._radius
        border.width: 1
        border.color: root._line
        ColumnLayout {
            id: body
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: root._pad
            spacing: root._gap
        }
    }

    Flickable {
        anchors.fill: parent
        contentHeight: content.implicitHeight + root._pad * 2
        clip: true
        onContentYChanged: root.scrollOffset = contentY

        ColumnLayout {
            id: content
            x: root._pad
            y: root._pad
            width: parent.width - root._pad * 2
            spacing: root._gap

            RowLayout {
                Layout.fillWidth: true
                spacing: root._gap
                Rectangle {
                    Layout.preferredWidth: 4
                    Layout.preferredHeight: ScreenTools.defaultFontPixelHeight * 2.1
                    radius: 2
                    color: root._teal
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: root._gap * 0.15
                    QGCLabel {
                        text: qsTr("磁干扰补偿")
                        color: root._ink
                        font.bold: true
                        font.pointSize: ScreenTools.largeFontPointSize
                    }
                    QGCLabel {
                        Layout.fillWidth: true
                        text: qsTr("Compensation · 模块预留，不影响实时采集与磁图显示")
                        color: root._muted
                        font.pointSize: ScreenTools.smallFontPointSize
                    }
                }
            }

            Card {
                QGCLabel {
                    text: qsTr("历史数据与原始曲线")
                    color: root._ink
                    font.bold: true
                    font.pointSize: ScreenTools.mediumFontPointSize
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: root._gap * 0.6
                    QGCComboBox {
                        Layout.fillWidth: true
                        model: root.savedFiles
                        textRole: "name"
                        onActivated: (index) => {
                            if (index >= 0 && index < root.savedFiles.length) {
                                root.historyPath = root.savedFiles[index].path
                                root.loadHistory()
                            }
                        }
                    }
                    QGCLabel { text: qsTr("Y 轴"); color: root._muted }
                    QGCComboBox {
                        Layout.preferredWidth: 200
                        model: root.historyData.headers || []
                        currentIndex: root.historyColumn
                        onActivated: (index) => { root.historyColumn = index; root.loadHistory() }
                    }
                    QGCCheckBox {
                        text: qsTr("去均值")
                        checked: root.historyRemoveMean
                        onClicked: { root.historyRemoveMean = checked; root.loadHistory() }
                    }
                    QGCButton { text: qsTr("刷新"); onClicked: { root.refreshFiles(); root.loadHistory() } }
                }
                Canvas {
                    id: historyChart
                    Layout.fillWidth: true
                    Layout.preferredHeight: 230
                    onPaint: {
                        var ctx = getContext("2d")
                        var values = root.historyData.values || []
                        var times = root.historyData.time || []
                        var w = width, h = height
                        ctx.clearRect(0, 0, w, h)
                        var left = 56, right = 14, top = 12, bottom = 26
                        var pw = Math.max(1, w - left - right)
                        var ph = Math.max(1, h - top - bottom)
                        ctx.strokeStyle = "#E1E8F0"; ctx.lineWidth = 1
                        for (var g = 0; g <= 4; ++g) {
                            var gy = top + ph * g / 4
                            ctx.beginPath(); ctx.moveTo(left, gy); ctx.lineTo(left + pw, gy); ctx.stroke()
                        }
                        if (values.length < 2) {
                            ctx.fillStyle = root._muted; ctx.font = "bold 13px 'Times New Roman'"
                            ctx.textAlign = "center"
                            ctx.fillText(root.historyData.error || qsTr("载入数据后显示原始曲线"), w/2, h/2)
                            return
                        }
                        var minV = Infinity, maxV = -Infinity
                        for (var i=0;i<values.length;i++) { minV=Math.min(minV,Number(values[i])); maxV=Math.max(maxV,Number(values[i])) }
                        if (maxV-minV<1e-9) { minV-=0.5; maxV+=0.5 }
                        var pad=(maxV-minV)*0.08; minV-=pad; maxV+=pad
                        ctx.strokeStyle = root._teal; ctx.lineWidth = 2; ctx.lineJoin="round"
                        ctx.beginPath()
                        for (var p=0;p<values.length;p++) {
                            var px=left+pw*p/(values.length-1)
                            var py=top+ph*(1-(Number(values[p])-minV)/(maxV-minV))
                            if (p===0) ctx.moveTo(px,py); else ctx.lineTo(px,py)
                        }
                        ctx.stroke()
                        ctx.fillStyle=root._muted; ctx.font="bold 11px 'Times New Roman'"; ctx.textAlign="right"
                        ctx.fillText(maxV.toFixed(2),left-6,top+10); ctx.fillText(minV.toFixed(2),left-6,top+ph)
                        ctx.textAlign="left"; ctx.fillText(times.length?String(times[0]):"--",left,h-8)
                        ctx.textAlign="right"; ctx.fillText(times.length?String(times[times.length-1]):"--",left+pw,h-8)
                        ctx.textAlign="center"; ctx.fillText(qsTr("时间"),left+pw/2,h-8)
                    }
                }
                QGCLabel {
                    Layout.fillWidth: true
                    text: qsTr("原始数据：%1  点数：%2  均值：%3")
                          .arg(root.historyPath).arg(root.historyData.count || 0).arg(root.historyData.mean || 0)
                    color: root._muted; elide: Text.ElideMiddle
                    font.pointSize: ScreenTools.smallFontPointSize * 0.85
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: root._gap
                Card {
                    Layout.fillWidth: true
                    QGCLabel { text: qsTr("标量补偿"); color: root._ink; font.bold: true; font.pointSize: ScreenTools.mediumFontPointSize }
                    QGCLabel { Layout.fillWidth: true; wrapMode: Text.WordWrap; text: qsTr("使用总场标量数据进行零点、日变和飞行方向干扰补偿。后续先加载原始曲线，再选择补偿区间与基准。"); color: root._muted; font.pointSize: ScreenTools.smallFontPointSize }
                    QGCButton { Layout.fillWidth: true; text: qsTr("标量补偿（待启用）"); enabled: false }
                }
                Card {
                    Layout.fillWidth: true
                    QGCLabel { text: qsTr("矢量补偿"); color: root._ink; font.bold: true; font.pointSize: ScreenTools.mediumFontPointSize }
                    QGCLabel { Layout.fillWidth: true; wrapMode: Text.WordWrap; text: qsTr("使用三轴磁通门、姿态和总场约束进行 Tolles-Lawson 或在线矢量补偿，保留原始数据。"); color: root._muted; font.pointSize: ScreenTools.smallFontPointSize }
                    QGCButton { Layout.fillWidth: true; text: qsTr("矢量补偿（待启用）"); enabled: false }
                }
            }

            Card {
                RowLayout {
                    Layout.fillWidth: true
                    spacing: root._gap
                    Rectangle {
                        Layout.preferredWidth: 44
                        Layout.preferredHeight: 44
                        radius: 22
                        color: "#E5F7F8"
                        QGCLabel {
                            anchors.centerIn: parent
                            text: "◎"
                            color: root._teal
                            font.pixelSize: 24
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: root._gap * 0.2
                        QGCLabel {
                            text: qsTr("补偿算法工作区")
                            color: root._ink
                            font.bold: true
                            font.pointSize: ScreenTools.mediumFontPointSize
                        }
                        QGCLabel {
                            Layout.fillWidth: true
                            text: qsTr("后续将在此接入 Tolles-Lawson 物理补偿、在线矢量补偿和物理引导多源融合补偿。当前阶段仅保留模块入口，不执行任何自动写入或飞行参数修改。")
                            color: root._muted
                            wrapMode: Text.WordWrap
                            font.pointSize: ScreenTools.smallFontPointSize
                        }
                    }
                }
            }

            Card {
                QGCLabel {
                    text: qsTr("规划中的能力")
                    color: root._ink
                    font.bold: true
                    font.pointSize: ScreenTools.mediumFontPointSize
                }
                Repeater {
                    model: [
                        { title: qsTr("Tolles-Lawson 物理补偿"), detail: qsTr("基于飞行姿态和磁通门分量的经典补偿模型") },
                        { title: qsTr("在线矢量补偿"), detail: qsTr("实时估计干扰项，不改变原始 CSV") },
                        { title: qsTr("物理引导多源融合"), detail: qsTr("融合标量、矢量和姿态数据，保留可追溯性") }
                    ]
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: root._gap * 0.6
                        Rectangle {
                            Layout.preferredWidth: 8
                            Layout.preferredHeight: 8
                            radius: 4
                            color: root._teal
                            opacity: 0.55
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            QGCLabel { text: modelData.title; color: root._ink; font.bold: true; font.pointSize: ScreenTools.smallFontPointSize }
                            QGCLabel { Layout.fillWidth: true; text: modelData.detail; color: root._muted; wrapMode: Text.WordWrap; font.pointSize: ScreenTools.smallFontPointSize * 0.9 }
                        }
                        QGCLabel { text: qsTr("预留"); color: root._teal; font.pointSize: ScreenTools.smallFontPointSize * 0.85 }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: note.implicitHeight + root._pad * 1.2
                radius: root._radius
                color: root._soft
                border.width: 1
                border.color: root._line
                QGCLabel {
                    id: note
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.margins: root._pad
                    text: qsTr("安全边界：补偿模块不会自动修改飞控参数、任务或磁测原始数据。算法启用前必须单独评审和验证。")
                    color: root._muted
                    wrapMode: Text.WordWrap
                    font.pointSize: ScreenTools.smallFontPointSize
                }
            }
            Item { Layout.fillHeight: true }
        }
    }
}
