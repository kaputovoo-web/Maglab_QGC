import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import QGC
import QGroundControl
import QGroundControl.Controls

Rectangle {
    id: root
    color: "#F6F9FB"
    readonly property var videoManager: QGroundControl.videoManager

    property string statusText: qsTr("待机")
    property bool statusOk: true
    property string lastFile: ""
    property string pendingPath: ""


    function newName(prefix, suffix) {
        return prefix + Qt.formatDateTime(new Date(), "yyyyMMdd_hhmmss_zzz") + "_" +
               Math.random().toString(36).substring(2, 10) + suffix
    }

    Connections {
        target: root.videoManager
        function onScreenshotComplete(success, filename) {
            if (!root.pendingPath || root.pendingPath !== filename) return
            timeout.stop()
            root.pendingPath = ""
            root.statusOk = success
            root.lastFile = success ? filename : ""
            root.statusText = success ? qsTr("截图已保存") : qsTr("截图失败")
        }
        function onRecordingChanged() {
            root.statusOk = true
            root.statusText = root.videoManager.recording ? qsTr("正在录像") : qsTr("录像已停止")
        }
    }

    Timer {
        id: timeout
        interval: 6000
        onTriggered: {
            root.pendingPath = ""
            root.statusOk = false
            root.statusText = qsTr("截图超时，请检查视频流")
        }
    }

    Flickable {
        anchors.fill: parent
        clip: true
        contentHeight: body.implicitHeight + 32
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar {}
        ColumnLayout {
            id: body
            width: Math.min(980, parent.width - 32)
            x: (parent.width - width) / 2
            y: 16
            spacing: 14
            MagUi.Card {
                RowLayout {
                    MagUi.Heading { text: qsTr("相机") }
                    Rectangle {
                        width: 9; height: 9; radius: 5
                        color: root.videoManager.recording ? "#C83D50" : root.videoManager.decoding ? "#087B7B" : "#9AABBA"
                    }
                    MagUi.Caption { text: root.videoManager.decoding ? qsTr("视频已连接") : qsTr("无视频信号") }
                }
                MagUi.Caption {
                    Layout.fillWidth: true
                    text: root.statusText + (root.lastFile ? "  ·  " + root.lastFile : "")
                    color: root.statusOk ? "#087B7B" : "#C83D50"
                    wrapMode: Text.WrapAnywhere
                }
            }
            GridLayout {
                Layout.fillWidth: true
                columns: root.width > 720 ? 2 : 1
                columnSpacing: 14
                rowSpacing: 14
                MagUi.Card {
                    Layout.preferredWidth: 420
                    Layout.fillHeight: true
                    RowLayout {
                        MagUi.Heading { text: qsTr("截图") }
                        MagUi.Action {
                            text: qsTr("保存截图")
                            primary: true
                            enabled: root.videoManager.decoding && MagLabPaths.storageReady && !root.pendingPath
                            onClicked: {
                                root.statusOk = true
                                root.lastFile = ""
                                root.statusText = qsTr("正在截图…")
                                const dir = MagLabPaths.sessionDir("photos", SimpleTest.saveFlag ? SimpleTest.recordingFile :
                                                                    MissionArchiveManager.currentSessionName, SimpleTest.surveyMode)
                                if (!dir) { root.statusOk = false; root.statusText = qsTr("照片目录不可写"); return }
                                root.pendingPath = dir + "/" + root.newName("vis", ".jpg")
                                timeout.restart()
                                root.videoManager.grabImage(root.pendingPath)
                            }
                        }
                    }
                    MagUi.Caption {
                        Layout.fillWidth: true
                        text: MagLabPaths.storageReady ? MagLabPaths.photoDir() : qsTr("存储不可用")
                        wrapMode: Text.WrapAnywhere
                    }
                }
                MagUi.Card {
                    Layout.preferredWidth: 420
                    Layout.fillHeight: true
                    RowLayout {
                        MagUi.Heading { text: qsTr("录像") }
                        MagUi.Action {
                            text: root.videoManager.recording ? qsTr("停止录像") : qsTr("开始录像")
                            primary: !root.videoManager.recording
                            danger: root.videoManager.recording
                            enabled: root.videoManager.decoding || root.videoManager.recording
                            onClicked: {
                                if (root.videoManager.recording) {
                                    mainWindow.showMessageDialog(qsTr("停止录像"), qsTr("停止并保存当前录像？"),
                                                                 Dialog.Yes | Dialog.Cancel,
                                                                 function() { root.videoManager.stopRecording() })
                                } else {
                                    root.statusOk = true
                                    root.lastFile = ""
                                    root.statusText = qsTr("正在开始录像…")
                                    root.videoManager.startRecording(root.newName("rec", ""))
                                }
                            }
                        }
                    }
                    MagUi.Caption {
                        Layout.fillWidth: true
                        text: QGroundControl.settingsManager.appSettings.videoSavePath
                        wrapMode: Text.WrapAnywhere
                    }
                }
            }
        }
    }
}
