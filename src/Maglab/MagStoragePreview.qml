pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QGC

Popup {
    id: root
    parent: Overlay.overlay
    anchors.centerIn: parent
    readonly property bool compact: width < 570 || height < 430
    readonly property bool isImage: imageUrl.toString().length > 0
    width: Math.max(0, Math.min(isImage ? 1240 : 980, (parent?.width ?? 1000) - 32))
    height: Math.max(0, Math.min(isImage ? 900 : 590, (parent?.height ?? 680) - 48))
    padding: compact ? 12 : 22
    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    background: Rectangle { color: "#FFFFFF"; radius: 16; border.color: "#D8E4EC" }
    Overlay.modal: Rectangle { color: "#5730475C" }

    property string filePath: ""
    property url imageUrl: ""
    property var result: ({})
    property int column: -1
    property bool removeMean: false
    readonly property bool ready: !query.busy && !!result.ok
    signal trashRequested(string path)

    function showFile(path, url) {
        query.cancel()
        filePath = path
        imageUrl = url
        column = -1
        removeMean = false
        result = ({})
        if (!isImage) reload()
        open()
    }
    function rename(oldPath, newPath) {
        if (filePath !== oldPath) return
        filePath = newPath
        if (query.busy) reload()
    }
    function reload() {
        query.loadHistory(filePath, column, removeMean)
    }
    function number(value) {
        return Number(value.toPrecision(8)).toString()
    }
    onClosed: {
        query.cancel()
        result = ({})
        imageUrl = ""
        filePath = ""
    }
    MagLabFileQuery {
        id: query
        onReady: data => {
            root.result = data
            root.column = data.column ?? -1
            // A new header list resets ComboBox to row zero, even for a mean-only refresh.
            channels.currentIndex = root.column
        }
    }

    contentItem: ColumnLayout {
        spacing: root.compact ? 8 : 15
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Rectangle { implicitWidth: 4; implicitHeight: 19; radius: 2; color: "#0B918B" }
            Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: root.filePath.split("/").pop()
                textFormat: Text.PlainText
                elide: Text.ElideMiddle
                font.pixelSize: root.compact ? 16 : 18
                font.weight: Font.DemiBold
                color: "#16354B"
            }
            MagUi.TrashButton { onClicked: root.trashRequested(root.filePath) }
            Rectangle { implicitWidth: 1; implicitHeight: 18; color: "#E1EAF0" }
            MagUi.Action {
                implicitWidth: 34
                horizontalPadding: 0
                flatStyle: true
                text: "×"
                font.pixelSize: 23
                Accessible.name: qsTr("关闭")
                onClicked: root.close()
            }
        }
        RowLayout {
            visible: !root.isImage
            Layout.fillWidth: true
            spacing: 8
            MagUi.Choice {
                id: channels
                Layout.preferredWidth: 310
                Layout.fillWidth: root.compact
                Layout.minimumWidth: 0
                model: root.result.headers || []
                enabled: count > 0
                Accessible.name: qsTr("数据通道")
                onActivated: index => {
                    root.column = index
                    root.reload()
                }
            }
            Item { Layout.fillWidth: true; visible: !root.compact }
            MagUi.FieldLabel { text: qsTr("去均值") }
            MagUi.Toggle {
                checked: root.removeMean
                enabled: !!root.result.headers?.length
                Accessible.name: qsTr("去均值")
                onClicked: {
                    root.removeMean = checked
                    root.reload()
                }
            }
        }
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 0
            clip: true
            MagPlot {
                anchors.fill: parent
                visible: !root.isImage && root.ready
                series: root.ready ? [{values: root.result.values, color: "#078580"}] : []
                times: root.result.time || []
                indices: root.result.indices || []
            }
            Image {
                id: image
                anchors.fill: parent
                visible: root.isImage
                asynchronous: true
                cache: false
                fillMode: Image.PreserveAspectFit
                sourceSize.width: 2048
                source: root.visible ? root.imageUrl : ""
            }
            BusyIndicator {
                anchors.centerIn: parent
                running: query.busy || image.status === Image.Loading
                visible: running
                width: 34
                height: 34
            }
            MagUi.FieldLabel {
                anchors.centerIn: parent
                text: root.isImage ? (image.status === Image.Error ? qsTr("无法读取图片") : "")
                                   : (!query.busy ? root.result.error || "" : "")
            }
        }
        Rectangle {
            visible: !root.isImage && root.height >= 320
            Layout.fillWidth: true
            implicitHeight: root.compact ? 52 : 62
            color: "#F3F8FA"
            radius: 10
            RowLayout {
                anchors.fill: parent
                spacing: 0
                Repeater {
                    model: [qsTr("采样点"), qsTr("原始均值"), qsTr("峰峰值")]
                    delegate: Item {
                        id: metric
                        required property int index
                        required property string modelData
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        Layout.fillHeight: true
                        Rectangle {
                            visible: metric.index > 0
                            anchors.verticalCenter: parent.verticalCenter
                            width: 1
                            height: parent.height * 0.52
                            color: "#D7E5EA"
                        }
                        Column {
                            anchors.centerIn: parent
                            width: parent.width - 8
                            spacing: 2
                            MagUi.FieldLabel {
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                text: metric.modelData
                            }
                            Text {
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                font.pixelSize: root.compact ? 14 : 17
                                font.weight: Font.DemiBold
                                color: metric.index === 2 ? "#087B7B" : "#183950"
                                fontSizeMode: Text.HorizontalFit
                                minimumPixelSize: 11
                                elide: Text.ElideRight
                                text: !root.ready ? "—" : metric.index === 0 ? root.result.count
                                      : root.number(metric.index === 1 ? root.result.mean : root.result.peakToPeak)
                            }
                        }
                    }
                }
            }
        }
    }
}
