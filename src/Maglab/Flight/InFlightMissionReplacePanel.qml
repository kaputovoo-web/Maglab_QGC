import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

Popup {
    id: root
    parent: Overlay.overlay
    modal: true
    focus: true
    padding: Math.round(ScreenTools.defaultFontPixelHeight * 0.9)
    width: Math.min(parent ? parent.width - 24 : 360, ScreenTools.defaultFontPixelHeight * 23)
    height: Math.min(parent ? parent.height - 24 : 600, content.implicitHeight + 2 * padding)
    x: parent ? Math.round((parent.width - width) / 2) : 0
    y: parent ? (parent.height - height) / 2 : 0
    closePolicy: locked ? Popup.NoAutoClose : Popup.CloseOnEscape

    property var controller: null
    property var planMasterController: null
    readonly property var vehicle: planMasterController?.managerVehicle ?? null
    readonly property bool partial: controller?.updateMode === 1
    readonly property var info: controller?.preview ?? ({})
    readonly property bool locked: !!controller?.busy || !!planMasterController?.syncInProgress
    readonly property bool previewed: !!controller?.ready
    readonly property bool canPreview: !!controller && !locked
    readonly property string rangeText: partial
        ? (info.replaceCount ? qsTr("#%1 – #%2").arg(info.updateStart).arg(info.updateEnd) : qsTr("无替换"))
        : qsTr("#1 – #%1").arg((info.newCount || 1) - 1)

    function confirmUpdate() {
        if (!previewed || locked || !controller.hasChanges) return
        const revision = info.revision
        const text = partial
            ? qsTr("%1，追加 %2 项。保持当前项 #%3。分批写入中断时，已确认的修改仍生效。")
                .arg(info.replaceCount ? qsTr("替换 %1").arg(rangeText) : rangeText).arg(info.appendCount).arg(info.currentIndex)
            : qsTr("保留 Home，重写 %1，从 #1 重新执行。%2")
                .arg(rangeText).arg(info.flying ? qsTr("空中跳过起飞指令，请核对返航和转换阶段。") : "")
        QGroundControl.showMessageDialog(root, qsTr("确认更新飞机 #%1").arg(info.vehicleId),
            text, Dialog.Yes | Dialog.Cancel, function() {
                if (root.opened && root.previewed && !root.locked && root.info.revision === revision) {
                    controller.uploadReplacement()
                }
            })
    }

    onOpened: {
        if (!controller || locked) return
        viewport.contentY = 0
        controller.reset()
        if (canPreview) controller.prepare()
    }
    component ActionButton: QGCButton {
        showBorder: false
        backRadius: 7
        backgroundColor: !enabled ? "#f0f3f6" : primary ? "#007b83" : "#e6eff4"
        textColor: !enabled ? "#7e8f9d" : primary ? "white" : "#163b52"
        leftPadding: 10
        rightPadding: 10
    }

    component Metric: ColumnLayout {
        required property string title
        required property string value
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        spacing: 4
        QGCLabel { text: parent.title; color: "#556c80" }
        QGCLabel {
            Layout.fillWidth: true
            text: parent.value
            textFormat: Text.PlainText
            font.bold: true
            color: "#15344a"
            wrapMode: Text.Wrap
        }
    }

    background: Rectangle { radius: 14; color: "white"; border.color: "#d9e4eb" }
    contentItem: Flickable {
        id: viewport
        contentWidth: width
        contentHeight: content.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ColumnLayout {
            id: content
            width: parent.width
            spacing: ScreenTools.defaultFontPixelHeight * 0.7
            RowLayout {
                QGCColoredImage {
                    Layout.preferredWidth: ScreenTools.defaultFontPixelHeight * 1.4
                    Layout.preferredHeight: Layout.preferredWidth
                    source: "qrc:/maglab/Images/RouteSync.svg"
                    color: "#00868c"
                }
                QGCLabel {
                    Layout.fillWidth: true
                    text: qsTr("航线更新")
                    color: "#15344a"
                    font.bold: true
                    font.pointSize: ScreenTools.largeFontPointSize
                }
                ActionButton { text: qsTr("关闭"); enabled: !root.locked; onClicked: root.close() }
            }
            QGCLabel {
                Layout.fillWidth: true
                color: "#007981"
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                text: root.vehicle ? qsTr("飞机 #%1   ·   %2   ·   %3").arg(root.vehicle.id)
                    .arg(root.vehicle.flightMode).arg(root.vehicle.armed ? qsTr("已解锁") : qsTr("未解锁")) : qsTr("未连接")
            }
            RowLayout {
                ActionButton {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    text: qsTr("部分更新")
                    primary: root.partial
                    enabled: !root.locked
                    onClicked: {
                        root.controller.reset()
                        root.controller.updateMode = 1
                        root.controller.prepare()
                    }
                }
                ActionButton {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    text: qsTr("全量替换")
                    primary: !root.partial
                    enabled: !root.locked
                    onClicked: { root.controller.updateMode = 0; root.controller.prepare() }
                }
            }
            RowLayout {
                ActionButton {
                    Layout.fillWidth: true
                    enabled: !root.locked
                    text: qsTr("核对飞控任务")
                    onClicked: root.controller.refreshBaseline()
                }
                ActionButton {
                    enabled: !root.locked
                    text: qsTr("返回编辑")
                    onClicked: root.close()
                }
            }
            Rectangle {
                visible: root.previewed
                Layout.fillWidth: true
                implicitHeight: metrics.implicitHeight + 28
                color: "#eef6f8"
                radius: 10
                GridLayout {
                    id: metrics
                    anchors.fill: parent
                    anchors.margins: 14
                    columns: 2
                    rowSpacing: 14
                    Metric { title: qsTr("当前项"); value: "#" + (root.info.currentIndex ?? "—") }
                    Metric { title: qsTr("任务项总数"); value: (root.info.oldCount ?? "—") + " → " + (root.info.newCount ?? "—") }
                    Metric { title: qsTr("替换范围"); value: root.rangeText }
                    Metric { title: root.partial ? qsTr("追加项数") : qsTr("重新执行"); value: root.partial ? String(root.info.appendCount ?? 0) : "#1" }
                }
            }
            QGCLabel {
                Layout.fillWidth: true
                visible: text.length > 0
                text: root.controller?.errorString || root.controller?.statusText || ""
                color: root.controller?.errorString ? "#b33738" : "#007981"
                wrapMode: Text.Wrap
                textFormat: Text.PlainText
            }
            RowLayout {
                ActionButton {
                    text: qsTr("刷新预览")
                    enabled: root.canPreview
                    onClicked: root.controller.prepare()
                }
                ActionButton {
                    Layout.fillWidth: true
                    text: root.partial ? qsTr("确认部分更新") : qsTr("确认全量替换")
                    primary: true
                    enabled: root.canPreview && root.previewed && root.controller.hasChanges
                    onClicked: root.confirmUpdate()
                }
            }
        }
    }
}
