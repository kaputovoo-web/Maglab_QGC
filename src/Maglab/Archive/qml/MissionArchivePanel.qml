/****************************************************************************
 *
 * (c) 2009-2020 QGROUNDCONTROL PROJECT <http://www.qgroundcontrol.org>
 *
 * QGroundControl is licensed according to the terms in the file
 * COPYING.md in the root of the source code directory.
 *
 ****************************************************************************/

import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts

import QGC
import QGroundControl
import QGroundControl.Controls

Item {
    id: root

    property var planMasterController
    onPlanMasterControllerChanged: {
        if (planMasterController) MissionArchiveManager.attachPlanController(planMasterController)
    }
    property int selectedIndex: -1
    signal archiveLoaded()

    readonly property real margin: ScreenTools.defaultFontPixelWidth * 0.75

    function statusText(status) {
        if (status === "waiting")     return qsTr("待执行")
        if (status === "running")     return qsTr("执行中")
        if (status === "completed")   return qsTr("已完成")
        if (status === "ended")       return qsTr("已结束")
        if (status === "interrupted") return qsTr("已中断")
        return qsTr("已保存")
    }

    function iconForChoice(choice, currentIcon) {
        switch (choice) {
        case 1: return "/qmlimages/PlanCreator/LLMPlanCreator.png"
        case 2: return "/qmlimages/PlanCreator/SketchPlanCreator.png"
        case 3: return "/qmlimages/PlanCreator/SurveyPlanCreator.png"
        case 4: return "/qmlimages/MapAddMission.svg"
        case 5: return "/qmlimages/MapDrawShape.svg"
        default: return currentIcon
        }
    }

    function archiveIndexForId(archiveId) {
        var currentEntries = MissionArchiveManager.entries
        for (var entryIndex = 0; entryIndex < currentEntries.length; entryIndex++) {
            if (currentEntries[entryIndex].id === archiveId) {
                return entryIndex
            }
        }
        return -1
    }

    property string errorText: ""
    readonly property var effectivePlanController: planMasterController
                                                   ? planMasterController
                                                   : (typeof globals !== "undefined" ? globals.planMasterControllerFlyView : null)

    Connections {
        target: MissionArchiveManager
        function onArchiveError(message) {
            root.errorText = message
            errorTimer.restart()
        }
    }

    Timer {
        id: errorTimer
        interval: 6000
        onTriggered: root.errorText = ""
    }

    function confirmDelete(archiveId, archiveName) {
        QGroundControl.showMessageDialog(root,
                    qsTr("Delete archived mission"),
                    qsTr("Delete '%1' and its cached plan? This cannot be undone.").arg(archiveName),
                    Dialog.Yes | Dialog.Cancel,
                    function() {
                        var currentIndex = root.archiveIndexForId(archiveId)
                        if (currentIndex >= 0 && MissionArchiveManager.entries[currentIndex].status !== "running") {
                            MissionArchiveManager.removeEntry(currentIndex)
                            root.selectedIndex = -1
                        }
                    })
    }

    Rectangle { anchors.fill: parent; color: "#F6F9FB"; radius: 10 }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: root.margin
        spacing: 10
        RowLayout {
            MagUi.Heading { text: qsTr("任务归档") + "  ·  " + archiveList.count }
            MagUi.Action {
                text: qsTr("保存任务")
                visible: !!root.planMasterController
                primary: true
                onClicked: MissionArchiveManager.saveNow()
            }
        }
        MagUi.Caption {
            Layout.fillWidth: true
            visible: !!text
            text: root.errorText
            wrapMode: Text.Wrap
            color: "#BD3648"
        }
        QGCListView {
            id: archiveList
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 10
            model: MissionArchiveManager.entries
            MagUi.Caption {
                anchors.centerIn: parent
                visible: archiveList.count === 0
                text: qsTr("暂无任务记录")
            }
            delegate: Rectangle {
                id: archiveCard
                required property int index
                required property var modelData
                readonly property var entry: modelData
                readonly property bool expanded: root.selectedIndex === index
                width: archiveList.width - 8
                height: details.implicitHeight + 24
                radius: 10
                border.color: expanded ? "#087B7B" : "#DCE6EE"
                color: "#FFFFFF"
                ColumnLayout {
                    id: details
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.margins: 12
                    spacing: 8
                    Item {
                        Layout.fillWidth: true
                        implicitHeight: summary.implicitHeight
                        ColumnLayout {
                            id: summary
                            width: parent.width
                            spacing: 6
                            RowLayout {
                                Image {
                                    Layout.preferredWidth: 28
                                    Layout.preferredHeight: 28
                                    source: archiveCard.entry.icon
                                    fillMode: Image.PreserveAspectFit
                                }
                                MagUi.Heading { text: archiveCard.entry.executionName || archiveCard.entry.name; font.pixelSize: 15 }
                                MagUi.Caption {
                                    text: root.statusText(archiveCard.entry.status)
                                    color: archiveCard.entry.status === "running" ? "#087B7B" : "#50697D"
                                }
                                MagUi.Caption { text: archiveCard.expanded ? "▴" : "▾" }
                            }
                            MagUi.Caption {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: archiveCard.entry.savedDate + "  " + archiveCard.entry.savedTime + "   ·   " + archiveCard.entry.type
                            }
                            MagUi.Caption {
                                Layout.fillWidth: true
                                visible: archiveCard.entry.hasExecution || archiveCard.entry.isWaiting
                                wrapMode: Text.Wrap
                                text: archiveCard.entry.flightDate + "  " + (archiveCard.entry.isWaiting ? qsTr("待执行") :
                                      archiveCard.entry.startTime + " – " + (archiveCard.entry.isRunning ? qsTr("现在") : archiveCard.entry.endTime))
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.selectedIndex = archiveCard.expanded ? -1 : archiveCard.index
                        }
                    }
                    Loader {
                        Layout.fillWidth: true
                        active: archiveCard.expanded
                        visible: active
                        sourceComponent: GridLayout {
                            columns: root.width > 720 ? 3 : 1
                            columnSpacing: 8
                            rowSpacing: 8
                            MagUi.Field {
                                id: nameEditor
                                Layout.fillWidth: true
                                text: archiveCard.entry.name
                                placeholderText: qsTr("任务名称")
                            }
                            MagUi.Choice {
                                id: iconSelector
                                Layout.fillWidth: true
                                Layout.preferredWidth: 155
                                model: [qsTr("保留图标"), qsTr("AI / 螺旋"), qsTr("手绘"), qsTr("测绘"), qsTr("航点"), qsTr("区域")]
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.maximumWidth: root.width > 720 ? 260 : Infinity
                                MagUi.Action {
                                    Layout.fillWidth: true
                                    text: qsTr("打开")
                                    primary: true
                                    enabled: !!root.effectivePlanController && archiveCard.entry.hasPlan
                                    onClicked: {
                                        if (MissionArchiveManager.loadEntry(archiveCard.index, root.effectivePlanController))
                                            root.archiveLoaded()
                                    }
                                }
                                MagUi.Action {
                                    Layout.fillWidth: true
                                    text: qsTr("应用")
                                    enabled: !!nameEditor.text.trim()
                                    onClicked: MissionArchiveManager.updateEntry(archiveCard.index, nameEditor.text,
                                                  root.iconForChoice(iconSelector.currentIndex, ""))
                                }
                                MagUi.Action {
                                    Layout.fillWidth: true
                                    text: qsTr("删除")
                                    danger: true
                                    enabled: archiveCard.entry.status !== "running"
                                    onClicked: root.confirmDelete(archiveCard.entry.id, archiveCard.entry.name)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
