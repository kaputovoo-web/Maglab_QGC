pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QGC

Popup {
    id: root
    property bool justSaved: false
    property string filePath: ""
    property string suffix: ""
    property string prefix: ""
    readonly property string stem: fileName.slice(0, fileName.length - suffix.length)
    property string errorText: ""
    readonly property string fileName: filePath.split("/").pop()
    readonly property bool compact: width < 430
    parent: Overlay.overlay
    width: Math.min(520, Math.max(0, (parent?.width ?? 544) - 24))
    height: form.implicitHeight + 2 * padding
    x: Math.round(((parent?.width ?? 0) - width) / 2)
    y: Math.max(8, Math.round(justSaved ? (parent?.height ?? 0) - height - 58
                                      : ((parent?.height ?? 0) - height) / 2))
    padding: compact ? 12 : 16
    modal: !justSaved
    focus: !justSaved
    closePolicy: trash.visible ? Popup.NoAutoClose : Popup.CloseOnEscape | Popup.CloseOnPressOutside
    background: Rectangle { radius: 12; color: "#FFFFFF"; border.color: "#BDD6DF" }

    function edit(path, recordingPrefix = "") {
        trash.close()
        filePath = path
        const match = fileName.match(/(?:_AMC|_ITLACNN)?\.(?:txt|csv)$/i)
        suffix = match ? match[0] : ""
        errorText = ""
        const configured = path.includes("/survey/sim/") ? "sim" : justSaved ? recordingPrefix : (MagSurveySettings.autoNumberTasks ? MagSurveySettings.taskPrefix : "")
        const tag = configured ? configured + "_" : ""
        prefix = justSaved || stem.startsWith(tag) ? tag : ""
        nameField.text = justSaved ? "" : stem.slice(prefix.length)
        open()
    }
    function applyName() {
        if (nameField.inputMethodComposing) return
        const tail = nameField.text.trim()
        if (!tail) {
            if (justSaved) close()
            return
        }
        const name = tail.startsWith(prefix) ? tail : prefix + tail
        if (name === prefix) return
        errorText = MagLabPaths.renameSurveyFile(filePath, name)
        if (!errorText) close()
    }
    MagTrashPopup { id: trash }
    Connections {
        target: MagLabPaths
        function onFileTrashed(path) {
            if (root.filePath === path) root.close()
        }
    }
    onClosed: {
        trash.close()
        filePath = ""
    }
    onOpened: {
        if (!justSaved) {
            nameField.forceActiveFocus()
            nameField.selectAll()
        }
    }
    Timer {
        // An untouched receipt must not take focus or hold up the next line.
        running: root.visible && root.justSaved && !trash.visible && !nameField.activeFocus &&
                 !nameField.text && !nameField.inputMethodComposing && !root.errorText
        interval: 15000
        onTriggered: root.close()
    }
    contentItem: ColumnLayout {
        id: form
        spacing: 10
        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            Text {
                text: root.justSaved ? qsTr("已保存") : qsTr("重命名")
                font.pixelSize: 16
                font.weight: Font.DemiBold
                color: root.justSaved ? "#087B7B" : "#18344D"
            }
            Text {
                Layout.fillWidth: true
                text: root.fileName
                textFormat: Text.PlainText
                horizontalAlignment: Text.AlignRight
                elide: Text.ElideMiddle
                font.pixelSize: 13
                color: "#537089"
            }
            MagUi.TrashButton {
                visible: root.justSaved
                onClicked: trash.ask(root.filePath)
            }
        }
        GridLayout {
            Layout.fillWidth: true
            columns: root.compact ? 1 : 2
            columnSpacing: 8
            rowSpacing: 8
            TextField {
                id: nameField
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                implicitHeight: acceptButton.implicitHeight
                placeholderText: root.justSaved ? qsTr("任务名称（可选）") : qsTr("文件名")
                placeholderTextColor: "#678196"
                font.pixelSize: 14
                color: "#18344D"
                selectByMouse: true
                leftPadding: prefixLabel.width + 10
                rightPadding: extension.width + 16
                onTextEdited: root.errorText = ""
                onAccepted: root.applyName()
                Keys.onEscapePressed: root.close()
                background: Rectangle {
                    radius: 7
                    color: "#F7FAFC"
                    border.color: root.errorText ? "#BA3046" : nameField.activeFocus ? "#087B7B" : "#D7E2E9"
                }
                Text {
                    id: prefixLabel
                    anchors.left: parent.left
                    anchors.leftMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, Math.max(0, parent.width * 0.45))
                    text: root.prefix
                    textFormat: Text.PlainText
                    color: "#087B7B"
                    elide: Text.ElideMiddle
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                }
                Text {
                    id: extension
                    anchors.right: parent.right
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.suffix
                    font.pixelSize: 12
                    color: "#537089"
                }
            }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                spacing: 6
                MagUi.Action {
                    horizontalPadding: 10
                    text: root.justSaved ? qsTr("保留") : qsTr("取消")
                    onClicked: root.close()
                }
                MagUi.Action {
                    id: acceptButton
                    horizontalPadding: 12
                    text: root.justSaved ? qsTr("命名") : qsTr("确定")
                    primary: true
                    enabled: nameField.text.trim().length > 0
                    onClicked: root.applyName()
                }
            }
        }
        Text {
            Layout.fillWidth: true
            visible: root.errorText.length > 0
            text: root.errorText
            color: "#BA3046"
            wrapMode: Text.Wrap
            font.pixelSize: 13
        }
    }
}
