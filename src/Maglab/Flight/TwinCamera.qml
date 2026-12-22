pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QGC
import QGroundControl

Rectangle {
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
    implicitHeight: stack.implicitHeight + 14
    color: "#d5092838"
    radius: 12
    border.color: "#525dcbd6"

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
    component Tool: Button {
        id: tool
        property bool highlight: false
        Layout.fillWidth: true
        implicitHeight: root.compact ? 26 : 28
        leftPadding: 5
        rightPadding: 5
        opacity: enabled ? 1 : 0.48
        background: Rectangle {
            radius: 6
            color: tool.highlight ? "#207675" : tool.down || tool.hovered ? "#35596d" : "#263f5264"
        }
        contentItem: Text {
            text: tool.text
            font.pixelSize: root.compact ? 11 : 12
            color: "#edfafa"
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }
    ColumnLayout {
        id: stack
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 7
        spacing: 4
        RowLayout {
            Layout.fillWidth: true
            Item {
                Layout.preferredWidth: 24
                Layout.preferredHeight: 26
                Text {
                    anchors.centerIn: parent
                    text: "⤡"
                    font.pixelSize: 17
                    color: grip.containsMouse || grip.pressed ? "#42e8d1" : "#c0f5f0"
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
            Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 54
                color: root.video.recording ? "#ff9486" : "#6ae6d4"
                font.pixelSize: root.compact ? 11 : 13
                font.bold: true
                text: root.finalizing ? qsTr("保存中") : root.starting ? qsTr("启动中") :
                      root.video.recording ? (root.firstFrame ? "● " + root.elapsed : qsTr("等关键帧")) :
                      root.video.decoding && root.videoSettings.videoSource.rawValue === root.videoSettings.rtspVideoSource
                      ? "RTSP" : qsTr("相机")
            }
            Tool { text: qsTr("相机控制"); highlight: root.cameraSettings; onClicked: root.cameraSettings = !root.cameraSettings }
            Tool { text: root.expanded ? "−" : "+"; Layout.maximumWidth: 28; onClicked: root.expanded = !root.expanded }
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
        RowLayout {
            visible: root.expanded || root.video.recording
            Tool { text: root.pending ? qsTr("保存中") : qsTr("拍照"); enabled: root.video.decoding && !root.pending; onClicked: root.capture() }
            Tool {
                text: root.video.recording ? qsTr("停止录像") : qsTr("录像")
                enabled: !root.starting && !root.finalizing && (root.video.recording || root.video.decoding)
                highlight: root.video.recording
                onClicked: root.toggleRecording()
            }
            Tool { text: root.showPhoto ? qsTr("实时") : qsTr("回看"); enabled: !!root.still; onClicked: root.showPhoto = !root.showPhoto }
        }
        RowLayout {
            visible: root.expanded
            Tool { text: qsTr("磁补偿"); onClicked: root.openModule(1, "", "") }
            Tool {
                text: qsTr("照片叠加 / 检测")
                highlight: true
                onClicked: root.openModule(4, root.unlocatedPhoto || root.evidence.photo || "", root.unlocatedPhoto ? "" : root.twinData)
            }
        }
        Text {
            Layout.fillWidth: true
            visible: text.length > 0 && root.expanded
            color: "#c6e1ed"
            font.pixelSize: 11
            wrapMode: Text.WrapAnywhere
            text: MagTwinSession.errorString || root.notice || (!root.video.decoding ? qsTr("等待视频流") : "")
        }
    }
}
