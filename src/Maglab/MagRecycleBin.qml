pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QGC

Popup {
    id: root
    parent: Overlay.overlay
    anchors.centerIn: parent
    width: Math.max(0, Math.min(776, (parent?.width ?? 824) - 28))
    // Leave the row actions in place while the user restores several items.
    property int capacity: 3
    height: Math.max(0, Math.min(114 + 67 * capacity, (parent?.height ?? 610) - 52))
    readonly property bool compact: width < 580
    padding: compact ? 12 : 20
    modal: true
    focus: true
    closePolicy: confirm.visible || purging ? Popup.NoAutoClose : Popup.CloseOnEscape | Popup.CloseOnPressOutside
    background: Rectangle { color: "#FFFFFF"; radius: 16; border.color: "#D8E4EC" }
    Overlay.modal: Rectangle { color: "#5730475C" }

    property var entries: []
    property string errorText: ""
    property bool purging: false
    property bool pendingRefresh: false

    function refresh() {
        if (query.busy || confirm.visible) pendingRefresh = true
        else query.refresh("trash", -1)
    }
    function label(relative) {
        const parts = relative.split("/")
        if (parts[0] === "magmap") return qsTr("磁图")
        if (parts[0] === "photo-overlays") return qsTr("叠加")
        if (parts[0] !== "survey") return qsTr("照片")
        if (parts[1] === "sim") return qsTr("仿真")
        if (/_AMC\.csv$/i.test(relative)) return "AMC"
        if (/_ITLACNN\.csv$/i.test(relative)) return "ITL-ACNN"
        return parts[1] === "vector" ? qsTr("矢量") : parts[1] === "scalar" ? qsTr("标量") : qsTr("数据")
    }
    onAboutToShow: {
        capacity = 3
        errorText = ""
        refresh()
    }
    onClosed: {
        confirm.close()
        entries = []
        pendingRefresh = false
        if (!purging) query.cancel()
    }
    Connections {
        target: MagLabPaths
        function onFileTrashed(path) { if (root.visible) root.refresh() }
        function onFileRestored(path) { if (root.visible) root.refresh() }
    }
    MagLabFileQuery {
        id: query
        onReady: result => {
            root.purging = false
            root.entries = result.entries
            root.capacity = Math.max(root.capacity, Math.min(6, root.entries.length))
            if (result.failed) root.errorText = qsTr("%1 项未删除").arg(result.failed)
            if (root.pendingRefresh) {
                root.pendingRefresh = false
                root.refresh()
            }
        }
    }
    MagTrashPopup {
        id: confirm
        onClosed: {
            if (root.visible && root.pendingRefresh && !root.purging) {
                root.pendingRefresh = false
                root.refresh()
            }
        }
        onPurgeConfirmed: paths => {
            root.errorText = ""
            root.purging = true
            query.purgeTrash(paths)
        }
    }
    contentItem: ColumnLayout {
        spacing: 12
        RowLayout {
            spacing: 9
            Rectangle { implicitWidth: 4; implicitHeight: 19; radius: 2; color: "#0B918B" }
            MagUi.SectionLabel { text: qsTr("回收站"); font.pixelSize: 18 }
            MagUi.Caption { text: root.entries.length }
            Item { Layout.fillWidth: true }
            MagUi.Action {
                enabled: !!root.entries.length && !query.busy
                text: qsTr("清空回收站")
                horizontalPadding: 9
                flatStyle: true
                contentItem: Text {
                    text: parent.text
                    font: parent.font
                    verticalAlignment: Text.AlignVCenter
                    horizontalAlignment: Text.AlignHCenter
                    color: parent.enabled ? "#C24734" : "#90A4B4"
                }
                onClicked: confirm.askPurge(root.entries.map(e => e.path), true)
            }
            Rectangle { implicitWidth: 1; implicitHeight: 18; color: "#DCE6ED" }
            MagUi.Action {
                enabled: !root.purging
                implicitWidth: 34
                horizontalPadding: 0
                flatStyle: true
                text: "×"
                font.pixelSize: 23
                Accessible.name: qsTr("关闭")
                onClicked: root.close()
            }
        }
        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: "#E3ECF1" }
        MagUi.Caption {
            visible: !!root.errorText
            Layout.fillWidth: true
            color: "#BA3046"
            text: root.errorText
            wrapMode: Text.Wrap
        }
        ListView {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            model: root.entries
            spacing: 3
            reuseItems: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar {}
            delegate: Rectangle {
                id: row
                required property var modelData
                width: list.width - 9
                height: 64
                radius: 9
                color: hover.hovered ? "#EDF7F8" : "#F6F9FB"
                HoverHandler { id: hover }
                ToolTip.visible: hover.hovered && !remove.hovered && !restore.hovered
                ToolTip.delay: 650
                ToolTip.text: modelData.relative
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: root.compact ? 9 : 12
                    anchors.rightMargin: 6
                    spacing: root.compact ? 4 : 10
                    Rectangle {
                        visible: !root.compact
                        implicitWidth: 75
                        implicitHeight: 26
                        radius: 7
                        color: "#E2F1F2"
                        Text {
                            anchors.centerIn: parent
                            text: root.label(row.modelData.relative)
                            font.pixelSize: 13
                            font.weight: Font.Medium
                            color: "#116C70"
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 4
                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: row.modelData.name
                            textFormat: Text.PlainText
                            font.pixelSize: 15
                            font.weight: Font.Medium
                            color: "#183950"
                            elide: Text.ElideMiddle
                        }
                        MagUi.Caption {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: (root.compact ? root.label(row.modelData.relative) + "  ·  " : "") + row.modelData.deleted
                            elide: Text.ElideRight
                        }
                    }
                    MagUi.Action {
                        id: restore
                        enabled: !query.busy
                        text: qsTr("恢复")
                        horizontalPadding: 12
                        onClicked: root.errorText = MagLabPaths.restoreFile(row.modelData.path)
                    }
                    MagUi.TrashButton {
                        id: remove
                        enabled: !query.busy
                        Accessible.name: qsTr("彻底删除")
                        onClicked: confirm.askPurge([row.modelData.path], false)
                    }
                }
            }
            MagUi.FieldLabel {
                anchors.centerIn: parent
                visible: !list.count && !query.busy
                text: qsTr("回收站为空")
                font.pixelSize: 16
            }
            BusyIndicator {
                anchors.centerIn: parent
                running: query.busy && (root.purging || !list.count)
                visible: running
                width: 36
                height: 36
            }
        }
    }
}
