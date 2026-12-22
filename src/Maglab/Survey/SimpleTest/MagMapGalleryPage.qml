import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import QGC
import QGroundControl
import QGroundControl.Controls

Rectangle {
    id: root
    color: "transparent"

    readonly property color _navy: "#0B2239"
    readonly property color _cyan: "#00A6B8"
    readonly property color _text: "#132B45"
    readonly property color _muted: "#607086"
    readonly property color _border: "#DCE5EE"
    readonly property real _margin: ScreenTools.defaultFontPixelWidth * 0.6
    readonly property real _cardPad: ScreenTools.defaultFontPixelWidth * 0.9
    readonly property real _radius: ScreenTools.defaultFontPixelWidth * 0.7
    property var files: []
    property int selectedIndex: -1
    readonly property string selectedPath: files[selectedIndex]?.path || ""
    function reload() {
        const previous = selectedPath
        files = MagLabPaths.imageFiles("magmap")
        selectedIndex = previous ? files.findIndex(f => f.path === previous) : (files.length ? 0 : -1)
    }
    Component.onCompleted: reload()

    ColumnLayout {
        anchors.fill: parent
        spacing: root._margin

        RowLayout {
            Layout.fillWidth: true
            spacing: root._margin
            MagUi.SectionLabel {
                Layout.fillWidth: true
                text: qsTr("磁图库")
                color: root._navy
                font.bold: true
                font.pixelSize: 18
            }
            MagUi.FieldLabel {
                text: qsTr("%1 个文件").arg(root.files.length)
                color: root._muted
            }
            QGCButton {
                text: qsTr("刷新")
                onClicked: root.reload()
            }
        }

        MagFilePicker {
            Layout.fillWidth: true
            title: qsTr("选择磁图")
            images: true
            model: root.files
            currentIndex: root.selectedIndex
            onRefreshRequested: root.reload()
            onActivated: index => root.selectedIndex = index
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: root._radius
                color: "#FFFFFF"
                border.width: 1
                border.color: root._border

                Image {
                    anchors.fill: parent
                    anchors.margins: root._margin
                    visible: root.selectedPath !== ""
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    cache: false
                    source: root.files[root.selectedIndex]?.url || ""
                }

                ColumnLayout {
                    anchors.centerIn: parent
                    width: parent.width * 0.78
                    visible: root.files.length === 0
                    spacing: root._margin
                    Rectangle {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.preferredWidth: 54
                        Layout.preferredHeight: 54
                        radius: 27
                        color: Qt.rgba(0.0, 0.65, 0.72, 0.10)
                        QGCLabel {
                            anchors.centerIn: parent
                            text: "∿"
                            color: root._cyan
                            font.pointSize: 24
                        }
                    }
                    QGCLabel {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: qsTr("还没有磁图")
                        color: root._navy
                        font.bold: true
                    }
                    MagUi.FieldLabel {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        text: qsTr("在“采集与磁图”中选择 CSV 并生成后，磁图会出现在这里。")
                        color: root._muted
                    }
                }
            }
        }

        MagUi.FieldLabel {
            Layout.fillWidth: true
            visible: root.selectedPath !== ""
            text: root.selectedPath
            color: root._muted
            elide: Text.ElideMiddle
        }
    }
}
