pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import QGC
import QGroundControl
import QGroundControl.Controls

Popup {
    id: root
    parent: Overlay.overlay
    width: parent ? parent.width : 0
    height: parent ? parent.height : 0
    modal: true
    focus: true
    padding: 0
    closePolicy: Popup.CloseOnEscape

    readonly property color _navy: "#102A43"
    readonly property color _bg: "#FFFFFF"
    readonly property color _muted: "#627D98"
    readonly property color _ok: "#2F9E7A"
    readonly property color _warn: "#D97706"
    readonly property var sensor: SimpleTest
    readonly property bool _narrow: width < 970

    signal magneticCurveVisibilityRequested(bool visible)
    property bool magneticCurveEnabled: false
    property int currentTab: 0
    property real _nowMs: Date.now()
    readonly property bool sensorOnline: sensor.collectionActive && sensor.lastSampleMs > 0 && (_nowMs - sensor.lastSampleMs) < 3000
    readonly property var moduleNames: [qsTr("实时数据"), qsTr("磁干扰补偿"), qsTr("磁图显示"), qsTr("数据存储"), qsTr("照片与磁图叠加")]


    Timer {
        interval: 1000
        running: root.visible
        repeat: true
        onTriggered: root._nowMs = Date.now()
    }

    property bool twinMode: false
    property var _pendingCapture: null

    function openFromTwin(tab, photo, data) {
        twinMode = true
        _pendingCapture = tab === 4 ? {photo: photo, data: data} : null
        currentTab = tab
        open()
        applyCapture()
    }

    function applyCapture() {
        if (!_pendingCapture || !photoPage.item || currentTab !== 4) return
        const capture = _pendingCapture
        _pendingCapture = null
        photoPage.item.selectTwinCapture(capture.photo, capture.data)
    }

    // One instance per visited module, scoped to this panel. Closing the popup
    // hides plots without deleting their data, controllers or clear markers.
    component PlotPage: Loader {
        required property bool selected
        anchors.fill: parent
        visible: root.visible && selected
        active: false
        asynchronous: true
        onVisibleChanged: if (visible && !active) active = true
    }

    background: Rectangle { color: root._bg }

    component DockButton: MagUi.Action {
        required property int tabIndex
        text: root.moduleNames[tabIndex]
        primary: root.currentTab === tabIndex
        flatStyle: true
        horizontalPadding: root.width < 660 ? 9 : 14
        onClicked: root.currentTab = tabIndex
    }

    component StatusDot: RowLayout {
        id: dot
        property string label
        property bool ok: true
        spacing: 4
        Rectangle {
            Layout.preferredWidth: 6
            Layout.preferredHeight: 6
            radius: 3
            color: dot.ok ? root._ok : root._warn
        }
        QGCLabel {
            text: dot.label
            color: root._muted
            font.pixelSize: 13
        }
    }

    contentItem: Item {
        ColumnLayout {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            spacing: 0

            ColumnLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 16
                Layout.rightMargin: 16
                Layout.topMargin: 10
                Layout.bottomMargin: 10
                spacing: 7

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    Image {
                        Layout.preferredWidth: 32
                        Layout.preferredHeight: 32
                        source: "qrc:/maglab/heu.svg"
                        fillMode: Image.PreserveAspectFit
                        mipmap: true
                    }
                    QGCLabel {
                        text: "MagLab"
                        color: root._navy
                        font.pixelSize: 20
                        font.weight: Font.Bold
                    }
                    Item { Layout.preferredWidth: 12; visible: !root._narrow }
                    Item {
                        id: desktopSlot
                        Layout.preferredWidth: root._narrow ? 0 : tabs.implicitWidth
                        Layout.preferredHeight: tabs.implicitHeight
                        visible: !root._narrow
                    }
                    Item { Layout.fillWidth: true }
                    RowLayout {
                        visible: root.width >= 1170
                        spacing: 12
                        StatusDot { label: qsTr("传感器"); ok: root.sensorOnline }
                        StatusDot { label: MagSurveySettings.transport === MagSurveySettings.Udp ? "UDP" : "TCP"; ok: root.sensor.udpListening }
                        StatusDot { label: qsTr("存储"); ok: MagLabPaths.storageReady }
                    }
                    MagUi.FieldLabel { visible: root.width > 440; text: qsTr("飞行曲线") }
                    MagUi.Toggle {
                        visible: root.width > 440
                        checked: root.magneticCurveEnabled
                        onToggled: {
                            root.magneticCurveEnabled = checked
                            root.magneticCurveVisibilityRequested(checked)
                        }
                    }
                    MagUi.Action {
                        text: qsTr("设置")
                        onClicked: {
                            root.close()
                            mainWindow.showSettingsTool()
                        }
                    }
                    MagUi.Action { text: qsTr("关闭"); onClicked: root.close() }
                }
                Flickable {
                    id: compactSlot
                    Layout.fillWidth: true
                    Layout.preferredHeight: tabs.implicitHeight
                    contentWidth: tabs.implicitWidth
                    contentHeight: height
                    visible: root._narrow
                    clip: true
                    Row {
                        id: tabs
                        parent: root._narrow ? compactSlot.contentItem : desktopSlot
                        spacing: 4
                        Repeater {
                            model: root.moduleNames.length
                            DockButton { required property int index; tabIndex: index }
                        }
                    }
                }
            }
            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: "#E1E9EF" }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.leftMargin: 12
                Layout.rightMargin: 12
                Layout.topMargin: 10
                Layout.bottomMargin: 12

                PlotPage {
                    id: realtimePage
                    selected: root.currentTab === 0
                    source: "qrc:/maglab/RealtimePage.qml"
                }
                PlotPage {
                    id: compensationPage
                    selected: root.currentTab === 1
                    source: "qrc:/maglab/CompensationPage.qml"
                    Binding {
                        target: compensationPage.item
                        property: "twinMode"
                        value: root.twinMode
                        when: !!compensationPage.item
                    }
                }
                PlotPage {
                    id: collectionPage
                    selected: root.currentTab === 2 || root.currentTab === 3
                    source: "qrc:/maglab/CollectionPage.qml"
                    Binding {
                        target: collectionPage.item
                        property: "module"
                        value: root.currentTab === 3 ? 2 : 1
                        when: !!collectionPage.item && collectionPage.selected
                        restoreMode: Binding.RestoreNone
                    }
                }
                // Keep the preview, viewport and any in-progress generation for this Fly View.
                PlotPage {
                    id: photoPage
                    selected: root.currentTab === 4
                    source: "qrc:/maglab/PhotoOverlayPage.qml"
                    Binding {
                        target: photoPage.item
                        property: "twinMode"
                        value: root.twinMode
                        when: !!photoPage.item
                    }
                    onLoaded: root.applyCapture()
                }
                BusyIndicator {
                    anchors.centerIn: parent
                    running: root.visible && (root.currentTab === 0 ? realtimePage :
                            root.currentTab === 1 ? compensationPage :
                            root.currentTab === 4 ? photoPage : collectionPage).status === Loader.Loading
                }
            }

        }
    }
}
