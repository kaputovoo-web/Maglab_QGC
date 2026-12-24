import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QGC

MagUi.Action {
    id: root
    property var model: []
    property int currentIndex: -1
    property string externalPath: ""
    property string title: qsTr("选择航磁数据")
    property bool locked: false
    property bool images: false
    property bool allowImport: false
    readonly property var selected: currentIndex >= 0 && currentIndex < model.length ? model[currentIndex] : null
    signal activated(int index)
    signal refreshRequested()
    signal importRequested()
    implicitWidth: 165
    Layout.minimumWidth: 0
    horizontalPadding: 8
    contentItem: Text {
        text: root.text
        color: root.enabled ? "#204461" : "#8293A3"
        font: root.font
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideMiddle
    }
    text: externalPath ? externalPath.split("/").pop() : selected ?
          (selected.mode === 2 ? qsTr("仿真") : selected.mode === 1 ? qsTr("矢量") : selected.mode === 0 ? qsTr("标量") : qsTr("未分类")) + " · " + selected.name : title
    ToolTip.visible: hovered && !popup.visible && !!(externalPath || selected)
    ToolTip.text: externalPath || selected?.path || ""
    ToolTip.delay: 600
    function browse() {
        refreshRequested()
        popup.open()
        browser.reset(selected?.mode ?? MagSurveySettings.mode)
    }
    onClicked: browse()
    Popup {
        id: popup
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(810, (parent?.width || 820) - 24)
        height: Math.min(650, (parent?.height || 670) - 24)
        padding: width < 500 ? 12 : 20
        modal: true
        focus: true
        background: Rectangle { radius: 14; color: "white"; border.color: "#DAE6ED" }
        contentItem: ColumnLayout {
            spacing: 11
            RowLayout {
                Layout.fillWidth: true
                MagUi.Heading { Layout.fillWidth: true; text: root.title; elide: Text.ElideRight }
                MagUi.Action {
                    visible: root.allowImport
                    text: qsTr("外部文件")
                    onClicked: { popup.close(); root.importRequested() }
                }
                MagUi.Action { text: qsTr("关闭"); onClicked: popup.close() }
            }
            MagFileBrowser {
                id: browser
                Layout.fillWidth: true
                Layout.fillHeight: true
                files: popup.visible ? root.model : []
                locked: root.locked
                images: root.images
                selectedPath: root.externalPath || root.selected?.path || ""
                onPicked: file => {
                    const i = root.model.findIndex(f => f.path === file.path)
                    if (i < 0) return
                    popup.close()
                    root.activated(i)
                }
            }
        }
    }
}
