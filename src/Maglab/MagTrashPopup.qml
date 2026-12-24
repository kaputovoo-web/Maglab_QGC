pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QGC

Popup {
    id: root
    parent: Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(392, Math.max(0, (parent?.width ?? 416) - 24))
    height: form.implicitHeight + 2 * padding
    padding: width < 340 ? 14 : 20
    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    background: Rectangle { color: "#FFFFFF"; radius: 15; border.color: "#DCE6ED" }
    Overlay.modal: Rectangle { color: "#49314A60" }

    property string filePath: ""
    property string errorText: ""
    property var purgeTargets: []
    property bool clearAll: false
    readonly property bool permanent: purgeTargets.length > 0
    signal purgeConfirmed(var paths)

    function askPurge(paths, all) {
        if (visible || !paths.length) return
        purgeTargets = paths.slice()
        clearAll = all
        ask(paths[0])
    }
    function ask(path) {
        if (!path || visible) return
        // Never resolve the file from a recycled list delegate after opening.
        filePath = path
        errorText = ""
        open()
    }
    onOpened: cancelButton.forceActiveFocus()
    onClosed: {
        filePath = ""
        purgeTargets = []
        clearAll = false
    }
    Connections {
        target: MagLabPaths
        function onSurveyFileRenamed(oldPath, newPath) {
            if (root.filePath === oldPath) root.close()
        }
        function onFileTrashed(path) {
            if (root.filePath === path) root.close()
        }
    }
    contentItem: ColumnLayout {
        id: form
        spacing: 12
        Text {
            text: root.clearAll ? qsTr("清空回收站？") : root.permanent ? qsTr("彻底删除？") : qsTr("移至 MagLab 回收站？")
            font.pixelSize: 18
            font.weight: Font.DemiBold
            color: "#18344D"
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4
            Text {
                Layout.fillWidth: true
                text: root.clearAll ? qsTr("共 %1 项").arg(root.purgeTargets.length) : root.filePath.split("/").pop()
                textFormat: Text.PlainText
                wrapMode: Text.WrapAnywhere
                maximumLineCount: 3
                elide: Text.ElideMiddle
                color: "#253F54"
                font.pixelSize: 15
            }
            Text {
                Layout.fillWidth: true
                text: root.permanent ? qsTr("删除后无法恢复") : root.filePath.split("/").slice(-4, -1).join("  /  ")
                textFormat: Text.PlainText
                elide: Text.ElideMiddle
                color: "#627D91"
                font.pixelSize: 13
            }
        }
        Text {
            visible: !!root.errorText
            Layout.fillWidth: true
            text: root.errorText
            color: "#BA3046"
            wrapMode: Text.Wrap
            font.pixelSize: 14
        }
        RowLayout {
            Layout.topMargin: 4
            Layout.alignment: Qt.AlignRight
            spacing: 8
            MagUi.Action {
                id: cancelButton
                text: qsTr("取消")
                onClicked: root.close()
            }
            MagUi.Action {
                text: root.clearAll ? qsTr("确认清空") : root.permanent ? qsTr("彻底删除") : qsTr("移至回收站")
                danger: true
                enabled: !!root.filePath
                onClicked: {
                    if (root.permanent) {
                        root.purgeConfirmed(root.purgeTargets)
                        root.close()
                    } else {
                        root.errorText = MagLabPaths.trashFile(root.filePath)
                    }
                }
            }
        }
    }
}
