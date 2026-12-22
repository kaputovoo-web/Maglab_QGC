import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

/// Expandable light navigation drawer opened from the QGC logo.
/// It deliberately covers only the left portion of the window; the map
/// remains visible through a very light dark scrim.
Item {
    id: root

    anchors.fill: parent
    visible:      false
    z:            QGroundControl.zOrderTopMost + 2

    property bool   opened:     false
    property string currentView: "fly"
    property string currentTool: ""
    property bool   advancedUI:  QGroundControl.corePlugin.showAdvancedUI

    readonly property real _panelWidth: Math.min(width - 16, Math.max(244, Math.min(320, ScreenTools.defaultFontPixelWidth * 31)))
    readonly property real _topOffset:  ScreenTools.toolbarHeight
    readonly property color _surface:   "#FFFFFF"
    readonly property color _soft:      "#F8FAFC"
    readonly property color _border:    "#E4EBF2"
    readonly property color _text:      "#263445"
    readonly property color _muted:     "#718096"
    readonly property color _accent:    "#008C9E"
    readonly property color _accentSoft: "#E7F6F8"

    signal requestClose()

    function open() {
        closeTimer.stop()
        opened = true
        visible = true
        forceActiveFocus()
    }

    function close() {
        opened = false
        closeTimer.restart()
    }

    function toggle() {
        if (opened) close()
        else open()
    }

    Timer {
        id: closeTimer
        interval: 240
        onTriggered: {
            if (!root.opened) root.visible = false
        }
    }

    // Dimmed, click-through-to-close area below the top toolbar.
    Rectangle {
        id: scrim
        x: 0
        y: root._topOffset
        width: parent.width
        height: parent.height - y
        color: "#190F172A"
        opacity: root.opened ? 1 : 0

        Behavior on opacity {
            NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
        }

        MouseArea {
            anchors.fill: parent
            onClicked: root.close()
        }
    }

    // The drawer itself.
    Rectangle {
        id: panel
        x: root.opened ? 8 : -width - 8
        y: root._topOffset + 8
        width: root._panelWidth
        height: Math.max(1, parent.height - y - 8)
        color: root._surface
        radius: 16
        border.width: 1
        border.color: root._border

        Behavior on x {
            NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
        }

        // Block map clicks on blank parts of the panel.
        MouseArea { anchors.fill: parent }

        ColumnLayout {
            id: content
            anchors.fill: parent
            anchors.margins: 13
            spacing: 0

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Image {
                    source:    "qrc:/maglab/heu.svg"
                    Layout.preferredWidth: 34
                    Layout.preferredHeight: 34
                    fillMode:  Image.PreserveAspectFit
                    smooth:     true
                    mipmap:     true
                }

                QGCLabel {
                    Layout.fillWidth: true
                    text: "MagLab"
                    font.pointSize: ScreenTools.mediumFontPointSize
                    font.weight: Font.DemiBold
                    color: root._text
                }

                Button {
                    objectName: "mainNavigation_closeButton"
                    Layout.preferredWidth: 32
                    Layout.preferredHeight: 32
                    padding:    0
                    flat:       true
                    hoverEnabled: !ScreenTools.isMobile
                    onClicked:  root.close()

                    background: Rectangle {
                        radius: width / 2
                        color: parent.hovered ? "#F1F5F9" : "transparent"
                    }

                    contentItem: QGCLabel {
                        text:               "×"
                        color:              root._muted
                        font.pointSize:     ScreenTools.largeFontPointSize
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment:   Text.AlignVCenter
                    }
                }
            }

            Item { Layout.preferredHeight: 14 }

            // Menu groups. Keep the existing navigation entry points and
            // objectNames so QML UI tests continue to find them.
            QGCFlickable {
                id: menuViewport
                indicatorColor: root._muted
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentHeight: menuColumn.implicitHeight
                flickableDirection: Flickable.VerticalFlick
                ColumnLayout {
                    id: menuColumn
                    width: menuViewport.width
                    spacing: 5

                    Repeater {
                        model: [
                            { label: qsTr("Fly View"), objectName: "toolbar_viewFly", icon: "/qmlimages/PaperPlane.svg", key: "fly" },
                            { label: qsTr("Plan View"), objectName: "toolbar_viewPlan", icon: "/qmlimages/Plan.svg", key: "plan" },

                            { label: qsTr("Vehicle Setup"), objectName: "toolbar_viewConfigure", icon: "/res/GearWithPaperPlane.svg", key: "configure" },
                            { label: qsTr("Application Settings"), objectName: "toolbar_viewSettings", icon: "qrc:/maglab/Images/Adjust.svg", key: "settings", visible: !QGroundControl.corePlugin.options.combineSettingsAndSetup },

                            { label: qsTr("Analyze"), objectName: "toolbar_viewAnalyze", icon: "/qmlimages/Analyze.svg", key: "analyze", visible: root.advancedUI }
                        ]

                        delegate: ColumnLayout {
                            id: menuDelegate
                            Layout.fillWidth: true
                            spacing: 0

                            required property int index
                            required property var modelData

                            visible: modelData.visible !== false
                            SidebarDivider {
                                lineColor: root._border
                                visible: index === 2 || index === 4
                                Layout.leftMargin: 10
                                Layout.rightMargin: 10
                                Layout.bottomMargin: 4
                            }

                            Button {
                                id: menuButton
                                objectName: modelData.objectName
                                Layout.fillWidth: true
                                Layout.preferredHeight: Math.max(44, ScreenTools.defaultFontPixelHeight * 2.55)
                                visible: modelData.visible !== false
                                hoverEnabled: !ScreenTools.isMobile
                                padding: 0

                                property bool selected: {
                                    if (modelData.key === "fly") return root.currentView === "fly"
                                    if (modelData.key === "plan") return root.currentView === "plan"
                                    if (modelData.key === "configure") return root.currentView === "tool" && root.currentTool === qsTr("Vehicle Configuration")
                                    if (modelData.key === "settings") return root.currentView === "tool" && (root.currentTool === qsTr("Application Settings") || root.currentTool === qsTr("Settings"))
                                    if (modelData.key === "analyze") return root.currentView === "tool" && root.currentTool === qsTr("Analyze Tools")
                                    return false
                                }

                                onClicked: {
                                    if (!mainWindow.allowViewSwitch()) return
                                    root.close()
                                    switch (modelData.key) {
                                    case "fly":     mainWindow.showFlyView(); break
                                    case "plan":    mainWindow.showPlanView(); break
                                    case "configure": mainWindow.showVehicleConfig(); break
                                    case "settings":  mainWindow.showSettingsTool(); break
                                    case "analyze":   mainWindow.showAnalyzeTool(); break
                                    }
                                }

                                background: Rectangle {
                                    radius: 10
                                    color: menuButton.selected ? root._accentSoft
                                           : (menuButton.hovered ? root._soft : "transparent")
                                    Behavior on color { ColorAnimation { duration: 140 } }
                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 3
                                        radius: 2
                                        height: menuButton.selected ? parent.height * 0.55 : 0
                                        color: root._accent
                                        Behavior on height { NumberAnimation { duration: 150 } }
                                    }
                                }

                                contentItem: RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    spacing: 11

                                    QGCColoredImage {
                                        source:     modelData.icon
                                        Layout.preferredWidth: 20
                                        Layout.preferredHeight: 20
                                        fillMode:   Image.PreserveAspectFit
                                        color:      menuButton.selected ? root._accent : root._muted
                                    }

                                    QGCLabel {
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                        text:       modelData.label
                                        color:      menuButton.selected ? root._accent : root._text
                                        font.weight: menuButton.selected ? 650 : 400
                                        font.pointSize: ScreenTools.defaultFontPointSize
                                    }

                                }
                            }
                        }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: root._border
                Layout.bottomMargin: 12
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                QGCLabel {
                    Layout.fillWidth: true
                    text:       QGroundControl.qgcVersion
                    color:      root._muted
                    font.pointSize: ScreenTools.smallFontPointSize
                    elide:      Text.ElideRight
                }

                Button {
                    objectName: "toolbar_viewClose"
                    text:       qsTr("退出应用")
                    flat:       true
                    padding:    6
                    hoverEnabled: !ScreenTools.isMobile
                    onClicked: {
                        if (!mainWindow.allowViewSwitch()) return
                        root.close()
                        mainWindow.close()
                    }

                    contentItem: QGCLabel {
                        text:       parent.text
                        horizontalAlignment: Text.AlignRight
                        verticalAlignment: Text.AlignVCenter
                        color:      parent.hovered ? "#D64545" : root._muted
                        font.pointSize: ScreenTools.defaultFontPointSize
                    }
                }
            }
        }

    }

    Keys.onEscapePressed: (event) => {
        if (root.opened) {
            root.close()
            event.accepted = true
        }
    }

    // Keep focus on the drawer so Escape is handled even when the pointer is
    // over the scrim.
    focus: opened
    activeFocusOnTab: true
}
