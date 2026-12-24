pragma ComponentBehavior: Bound
import QtQuick
import QGC
import QGroundControl

Item {
    id: root
    visible: false
    property bool twinMode: false
    readonly property var video: QGroundControl.videoManager
    readonly property var vehicle: QGroundControl.multiVehicleManager.activeVehicle
    readonly property var evidence: MagTwinSession.evidence
    property var pending: null
    signal saved(string path, bool located, real agl)
    signal notify(string text)

    Connections {
        target: MagLabPaths
        function onSurveyPathChanged(oldPath, newPath) {
            if (!root.pending) return
            if (root.pending.raw === oldPath) root.pending.raw = newPath
            if (root.pending.data === oldPath) root.pending.data = newPath
        }
    }

    PhotoOverlayController { id: photos }
    function capture() {
        if (!video.decoding || pending) return
        const dir = MagLabPaths.sessionDir("photos", SimpleTest.saveFlag ? SimpleTest.recordingFile :
                                               MissionArchiveManager.currentSessionName, SimpleTest.surveyMode)
        if (!dir) { notify(qsTr("照片目录不可写")); return }
        const stamp = Qt.formatDateTime(new Date(), "yyyyMMdd_HHmmss_zzz")
        const name = String(MissionArchiveManager.currentSessionName).replace(/[\\/]/g, "_")
        const path = dir + "/" + name + "_photo_" + stamp + ".jpg"
        const v = vehicle
        const c = v?.coordinate
        const altitude = v?.altitudeAMSL?.rawValue
        const pose = [c?.longitude, c?.latitude, Number.isFinite(altitude) ? altitude : c?.altitude,
                      v?.roll?.rawValue, v?.pitch?.rawValue, v?.heading?.rawValue]
        const valid = c?.isValid && (c.longitude !== 0 || c.latitude !== 0)
                      && !v?.vehicleLinkManager?.communicationLost && pose.every(Number.isFinite)
        const agl = v?.altitudeAboveTerr?.rawValue
        pending = {path: path, pose: valid ? pose : null, agl: Number.isFinite(agl) && agl > 0 ? agl : 0,
                   data: SimpleTest.saveFlag ? SimpleTest.recordingFile : "", raw: evidence.raw || ""}
        captureCheck.restart()
        video.grabImage(path)
    }
    // A local camera may finish its asynchronous VideoOutput grab after
    // the receiver callback. Only accept a complete JPEG at our own path.
    Timer {
        id: captureCheck
        interval: 150
        repeat: true
        property int attempts: 0
        onRunningChanged: if (running) attempts = 0
        onTriggered: {
            if (!root.pending) { stop(); return }
            root.finishCapture(root.pending.path)
            if (root.pending && ++attempts >= 40) {
                stop()
                root.pending = null
                root.notify(qsTr("未收到截图，请检查视频流"))
            }
        }
    }
    Connections {
        target: root.video
        function onScreenshotComplete(success, filename) {
            if (!root.pending || filename !== root.pending.path) return
            if (!success && root.video.isStreamSource) {
                captureCheck.stop()
                root.pending = null
                root.notify(qsTr("截图失败，请检查视频流"))
                return
            }
            root.finishCapture(filename)
        }
    }
    function finishCapture(filename) {
        const req = pending
        if (!req || filename !== req.path || !photos.captureReady(filename)) return
        captureCheck.stop()
        pending = null
        const p = req.pose
        if (!p || !photos.writeCaptureSidecar(filename, p[0], p[1], p[2], p[3], p[4], p[5], req.agl)) {
            root.notify(qsTr("照片已保存，缺少有效位姿，未关联"))
            root.saved(filename, false, 0)
            return
        }
        if (req.raw !== (root.evidence.raw || "")) {
            root.notify(qsTr("已保存至上一测次的照片目录"))
            return
        }
        if (twinMode) MagTwinSession.publish("capture", {photo: filename, photoData: req.data, pose: p, agl: req.agl})
        root.notify(qsTr("已保存照片与位姿"))
        root.saved(filename, true, req.agl)
    }
}
