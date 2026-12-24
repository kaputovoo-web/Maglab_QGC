pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts
import QGC
import QGroundControl

Item {
    id: root
    readonly property var video: QGroundControl.videoManager
    readonly property var videoSettings: QGroundControl.settingsManager.videoSettings
    property alias viewport: viewport
    property bool expanded: true
    property bool cameraSettings: false
    property bool showPhoto: false
    property bool detached: false
    readonly property var pending: snapshot.pending
    property string unlocatedPhoto: ""
    property string notice: ""
    property bool starting: false
    property bool finalizing: false
    property double firstFrame: 0
    property int durationSeconds: 0
    readonly property bool compact: width < 245
    readonly property string elapsed: String(Math.floor(durationSeconds / 60)).padStart(2, "0")
                                      + ":" + String(durationSeconds % 60).padStart(2, "0")
    signal resizeRequested(real value)
    readonly property var evidence: MagTwinSession.evidence
    readonly property string twinData: {
        if (!evidence.photo) return evidence.corrected || evidence.data || evidence.raw || ""
        if (!evidence.photoData) return ""
        return evidence.corrected && evidence.original === evidence.photoData ? evidence.corrected : evidence.photoData
    }
    readonly property string still: unlocatedPhoto || evidence.overlay || evidence.photo || ""
    signal openModule(int tab, string photo, string data)
    implicitWidth: 282
    readonly property bool busy: video.recording || starting || finalizing
    readonly property int foldedWidth: busy ? 158 : 78
    readonly property string recordingStatus: finalizing ? qsTr("保存中") : starting ? qsTr("启动中")
                                              : firstFrame ? elapsed : qsTr("等关键帧")
    implicitHeight: expanded ? stack.implicitHeight : folded.height
    onExpandedChanged: if (!expanded) cameraSettings = false

    onStillChanged: if (!still) showPhoto = false
    function capture() { snapshot.capture() }
    MagLabCapture {
        id: snapshot
        twinMode: true
        onNotify: text => {
            root.notice = text
            expiry.restart()
        }
        onSaved: (path, located, agl) => {
            root.unlocatedPhoto = located ? "" : path
        }
    }
    Component.onCompleted: {
        if (video.recording) firstFrame = video.recordingStartTime()
    }
    function inform(text) {
        notice = text
        expiry.restart()
    }
    function toggleRecording() {
        if (finalizing || starting) return
        notice = ""
        if (video.recording) {
            finalizing = true
            transitionTimeout.restart()
            video.stopRecording()
        } else if (video.decoding) {
            starting = true
            firstFrame = 0
            durationSeconds = 0
            transitionTimeout.restart()
            video.startRecording(Qt.formatDateTime(new Date(), "yyyy-MM-dd_hh.mm.ss.zzz"))
        }
    }
    Connections {
        target: root.video
        function onRecordingChanged(active) {
            transitionTimeout.stop()
            root.starting = false
            if (!active) {
                root.firstFrame = 0
                root.finalizing = false
            }
        }
        function onRecordingStarted(filename) {
            root.firstFrame = root.video.recordingStartTime()
            root.durationSeconds = 0
        }
        function onRecordingFinished(filename) {
            root.inform(qsTr("已保存 · %1").arg(filename.split(/[\\/]/).pop()))
        }
        function onRecordingError(reason) {
            transitionTimeout.stop()
            root.starting = root.finalizing = false
            root.inform(reason)
        }
    }
    Timer {
        id: transitionTimeout
        interval: 8000
        onTriggered: {
            root.starting = root.finalizing = false
            root.inform(qsTr("录像响应超时，请检查视频流"))
        }
    }
    Timer {
        running: root.video.recording && root.firstFrame > 0
        repeat: true
        interval: 500
        onTriggered: root.durationSeconds = Math.max(0, Math.floor((Date.now() - root.firstFrame) / 1000))
    }
    Timer { id: expiry; interval: 5500; onTriggered: root.notice = "" }
    component Tool: Basic.Button {
        id: tool
        display: AbstractButton.IconOnly
        Accessible.name: text
        property bool highlight: false
        property color tint: highlight ? "#83eee0" : "#e2f2f7"
        readonly property int iconSize: root.compact ? 14 : 16
        Layout.fillWidth: true
        implicitHeight: root.compact ? 28 : 30
        padding: 3
        spacing: root.compact ? 4 : 6
        font.pixelSize: root.compact ? 11 : 12
        font.weight: Font.Medium
        icon.width: iconSize
        icon.height: iconSize
        icon.color: tint
        palette.buttonText: tint
        opacity: enabled ? 1 : 0.56
        hoverEnabled: true
        ToolTip.visible: hovered && display === AbstractButton.IconOnly
        ToolTip.delay: 500
        ToolTip.text: text
        background: Rectangle {
            radius: 6
            color: tool.down ? "#196164" : tool.hovered || tool.visualFocus ? "#ba195061" :
                   tool.highlight ? "#b2135959" : "transparent"
        }
    }
    // Keep the same video sink and recording session when only the controls fold.
    Rectangle {
        id: folded
        visible: !root.expanded
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        width: root.foldedWidth
        height: 32
        radius: 8
        color: "#b008273a"
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 7
            anchors.rightMargin: 4
            spacing: 3
            Rectangle {
                implicitWidth: 6
                implicitHeight: 6
                radius: 3
                color: root.busy ? "#ff8379" : root.notice ? "#ffcc79" : root.video.decoding ? "#59e3ce" : "#9fbecb"
            }
            Tool {
                display: AbstractButton.TextOnly
                text: root.busy ? root.recordingStatus + "  ▴" : qsTr("视频 ▴")
                Accessible.name: qsTr("展开视频")
                onClicked: root.expanded = true
            }
            Tool {
                visible: root.busy
                Layout.maximumWidth: 34
                enabled: root.video.recording && !root.finalizing
                text: qsTr("停止录像")
                tint: "#ffaca3"
                icon.source: "qrc:/InstrumentValueIcons/video-camera.svg"
                onClicked: root.toggleRecording()
            }
        }
    }
    ColumnLayout {
        id: stack
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        visible: root.expanded
        spacing: 3
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: header.implicitHeight
            radius: 7
            color: "#93042131"
            RowLayout {
                id: header
                anchors.fill: parent
                spacing: 3
                Item {
                    Layout.preferredWidth: 24
                    Layout.preferredHeight: 26
                    Repeater {
                        model: 2
                        Rectangle {
                            required property int index
                            width: 8 + index * 6
                            height: 1.5
                            x: 4
                            y: 8 + index * 3
                            radius: 1
                            rotation: -45
                            color: grip.containsMouse || grip.pressed ? "#42e8d1" : "#a5c8d6"
                        }
                    }
                    MouseArea {
                        id: grip
                        objectName: "twinCameraResize"
                        anchors.fill: parent
                        hoverEnabled: true
                        preventStealing: true
                        cursorShape: Qt.SizeFDiagCursor
                        property point start
                        property real initialWidth
                        onPressed: mouse => {
                            start = mapToItem(null, mouse.x, mouse.y)
                            initialWidth = root.width
                        }
                        onPositionChanged: mouse => {
                            if (!pressed) return
                            const p = mapToItem(null, mouse.x, mouse.y)
                            const dx = start.x - p.x
                            const dy = (start.y - p.y) * 16 / 9
                            root.resizeRequested(Math.max(1, initialWidth + (Math.abs(dx) >= Math.abs(dy) ? dx : dy)))
                        }
                        onDoubleClicked: root.resizeRequested(0)
                        ToolTip.visible: containsMouse && !pressed
                        ToolTip.delay: 650
                        ToolTip.text: qsTr("拖动调整大小，双击还原")
                    }
                }
                Rectangle {
                    implicitWidth: 6
                    implicitHeight: 6
                    radius: 3
                    color: root.video.recording ? "#ff766e" : root.video.decoding ? "#59e3ce" : "#9fbecb"
                }
                Text {
                    Layout.fillWidth: true
                    Layout.leftMargin: 3
                    elide: Text.ElideRight
                    color: root.video.recording ? "#ffaca3" : root.video.decoding ? "#dcf7f6" : "#bad5e0"
                    font.pixelSize: root.compact ? 11 : 12
                    font.weight: Font.Medium
                    text: root.busy ? root.recordingStatus :
                          root.showPhoto ? qsTr("回看") : !root.video.decoding ? qsTr("无信号") :
                          root.videoSettings.videoSource.rawValue === root.videoSettings.rtspVideoSource
                          ? "RTSP" : qsTr("相机")
                }
                Tool {
                    Layout.maximumWidth: 30
                    text: qsTr("相机控制")
                    display: AbstractButton.IconOnly
                    icon.source: "qrc:/maglab/Images/Adjust.svg"
                    highlight: root.cameraSettings
                    onClicked: root.cameraSettings = !root.cameraSettings
                }
                Tool {
                    Layout.maximumWidth: 30
                    text: qsTr("收起相机")
                    display: AbstractButton.IconOnly
                    icon.source: "qrc:/res/chevron-down.svg"
                    onClicked: root.expanded = false
                }
            }
        }
        Rectangle {
            id: picture
            Layout.fillWidth: true
            Layout.preferredHeight: width * 9 / 16
            visible: root.expanded && (root.video.decoding || root.showPhoto)
            color: "#071925"
            clip: true
            Item { id: viewport; anchors.fill: parent; visible: !root.showPhoto }
            Image {
                anchors.fill: parent
                visible: root.showPhoto
                source: visible && root.still ? Qt.resolvedUrl("file://" + root.still) : ""
                sourceSize.width: 768
                asynchronous: true
                cache: false
                fillMode: Image.PreserveAspectFit
            }
            Text {
                anchors.centerIn: parent
                visible: !root.showPhoto && root.detached
                text: qsTr("视频已在独立窗口打开")
                color: "#d6ecf4"
            }
        }
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: controls.implicitHeight + 4
            radius: 7
            color: "#ae052333"
            visible: root.expanded || root.video.recording
            RowLayout {
                id: controls
                anchors.fill: parent
                anchors.margins: 2
                spacing: 2
                Tool {
                    text: root.pending ? qsTr("保存中") : qsTr("拍照")
                    icon.source: "qrc:/maglab/Images/Capture.svg"
                    enabled: root.video.decoding && !root.pending
                    onClicked: root.capture()
                }
                Tool {
                    text: root.video.recording ? qsTr("停止录像") : qsTr("录像")
                    icon.source: "qrc:/InstrumentValueIcons/video-camera.svg"
                    enabled: !root.starting && !root.finalizing && (root.video.recording || root.video.decoding)
                    tint: root.video.recording ? "#ffaaa1" : "#e2f2f7"
                    onClicked: root.toggleRecording()
                }
                Tool {
                    text: root.showPhoto ? qsTr("实时") : qsTr("回看")
                    icon.source: "qrc:/InstrumentValueIcons/photo.svg"
                    highlight: root.showPhoto
                    enabled: !!root.still
                    onClicked: root.showPhoto = !root.showPhoto
                }
                Rectangle { implicitWidth: 1; implicitHeight: 14; color: "#42b8e0ed" }
                Tool {
                    text: qsTr("磁补偿")
                    icon.source: "qrc:/maglab/Images/Pulse.svg"
                    tint: "#bce5eb"
                    onClicked: root.openModule(1, "", "")
                }
                Tool {
                    text: qsTr("照片叠加 / 检测")
                    icon.source: "qrc:/InstrumentValueIcons/layers.svg"
                    tint: "#97e7dc"
                    onClicked: root.openModule(4, root.unlocatedPhoto || root.evidence.photo || "", root.unlocatedPhoto ? "" : root.twinData)
                }
            }
        }
        Text {
            Layout.fillWidth: true
            visible: text.length > 0 && root.expanded
            color: "#f1fbff"
            style: Text.Outline
            styleColor: "#153446"
            font.pixelSize: 11
            wrapMode: Text.WrapAnywhere
            text: MagTwinSession.errorString || root.notice
        }
    }
}
