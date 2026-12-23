pragma ComponentBehavior: Bound

import QtQuick
import QtWebEngine

import QGC
import QGroundControl
import QGroundControl.Controls

/// Read-only vehicle view for the offline Three.js backend (map3DMode 3).
Item {
    id: root

    // A tool drawer can cover the flight page without hiding its item tree.
    readonly property var hostWindow: Window.window
    readonly property bool presenting: visible && (!hostWindow || !hostWindow.currentView || hostWindow.currentView === "fly")
    readonly property string flightTimeText: telemetry.flightTimeText
    property real toolbarInset: 0
    property size cameraDockSize: Qt.size(0, 0)
    property var displayFrame: ({})
    property bool videoRequested: false
    property bool active: false
    property var planController: null
    property var magneticPoints: []
    property bool followVehicle: false
    property real vehicleAgl: NaN
    property real metersPerPixel: NaN
    signal coordinateClicked(real lon, real lat)
    property string statusText: qsTr("离线 3D 未启动")
    readonly property var visualItems: planController ? planController.missionController.visualItems : null

    // Camera settings must never navigate WebEngine or discard the live survey.
    readonly property string pageUrl: "qrc:///amap/offline/index.html" + (Qt.platform.os === "windows" ? "?win=1" : "")
    readonly property var cameraFov: {
        const settings = QGroundControl.settingsManager.videoSettings
        return {visible: settings.cameraFovVisible.rawValue, vertical: settings.cameraFovVertical.rawValue,
                horizontal: settings.cameraFovHorizontal.rawValue, opacity: settings.cameraFovOpacity.rawValue}
    }
    function _sendCameraFov() {
        if (_ready && webLoader.item) {
            webLoader.item.runJavaScript("window.maglabOffline.setCameraFov(" + JSON.stringify(cameraFov) + ")")
        }
    }
    onCameraFovChanged: Qt.callLater(root._sendCameraFov)

    function _sendViewport() {
        if (presenting && _ready && webLoader.item) {
            webLoader.item.runJavaScript("window.maglabOffline.viewport(" + JSON.stringify(
                {top: toolbarInset, dockWidth: cameraDockSize.width, dockHeight: cameraDockSize.height}) + ")")
        }
    }
    onToolbarInsetChanged: _sendViewport()
    onCameraDockSizeChanged: Qt.callLater(root._sendViewport)
    readonly property var _vehicle: QGroundControl.multiVehicleManager.activeVehicle

    readonly property bool _connected: !!(_vehicle && _vehicle.vehicleLinkManager
                                         && !_vehicle.vehicleLinkManager.communicationLost)
    property bool _ready: false
    property int _pageEpoch: 0
    onPresentingChanged: {
        if (!presenting) {
            videoRequested = false
        }
        if (!_ready || !webLoader.item) return
        webLoader.item.runJavaScript("window.maglabOffline.setActive(" + presenting + ")")
        if (presenting) {
            _sendViewport()
            _pushVehicle()
            _pushRoute()
            _pushMagneticPoints()
        }
    }
    property int _session: 0
    property bool _pending: false

    // Read the existing receiver synchronously at dataUpdated, before the
    // next datagram replaces its fields. Never attach a probe fix to a UAV ID.
    property var _samples: []
    property int _generation: 0
    property int _surveyMode: SimpleTest.surveyMode
    on_SurveyModeChanged: _resetSurvey()
    property bool _batchPending: false

    Connections {
        target: MagSurveySettings
        function onMagMapSettingsChanged() { root._sendSurveySettings() }
    }

    function _sendSurveySettings(error = "") {
        if (!_ready || !webLoader.item) return
        const settings = {
            interpolation: MagSurveySettings.magMapInterpolation,
            levels: MagSurveySettings.magMapLevels,
            gridSize: MagSurveySettings.magMapGridSize
        }
        webLoader.item.runJavaScript("window.maglabOffline.setSurveySettings(" + JSON.stringify(settings)
                                     + "," + SimpleTest.saveFlag + "," + SimpleTest.udpListening
                                     + "," + JSON.stringify(error) + ")")
    }

    Connections {
        target: MagTwinSession
        function onEvidenceChanged() {
            root._pushEvidence()
            root._pushDetection()
        }
    }
    function _pushEvidence() {
        if (!_ready || !webLoader.item) return
        const e = MagTwinSession.evidence
        const packet = {matchesSurvey: !!e.raw && (e.data === e.raw || (e.original === e.raw && e.data === e.corrected)),
                        image: e.image, corners: e.corners, detections: (e.detections || []).slice(0, 256),
                        algorithm: e.algorithm, data: e.data?.split(/[\\/]/).pop(),
                        corrected: e.corrected?.split(/[\\/]/).pop()}
        webLoader.item.runJavaScript("window.maglabOffline.setEvidence(" + JSON.stringify(packet) + ")")
    }

    property bool _keepPrevious: true
    property string _completedFile: ""
    property int _resultCount: -1
    property string _detectError: ""

    function _pushDetection() {
        if (!_ready || !webLoader.item) return
        const state = {available: !SimpleTest.saveFlag && !!_completedFile && detector.libtorchAvailable
                                 && _completedFile === SimpleTest.recordingFile
                                 && _completedFile === MagTwinSession.evidence.raw,
                       busy: detector.busy, count: _resultCount, error: _detectError}
        webLoader.item.runJavaScript("window.maglabOffline.setDetection(" + JSON.stringify(state) + ")")
    }

    YoloDetectionController {
        id: detector
        property int runGeneration: -1
        onFinished: function(success) {
            // A worker can finish after a second recording or sensor switch.
            if (runGeneration !== root._generation || SimpleTest.saveFlag || dataPath !== root._completedFile
                    || MagTwinSession.evidence.raw !== dataPath) {
                root._pushDetection()
                return
            }
            if (success) {
                const points = detections.filter(d => Number.isFinite(d.centerLon) && Number.isFinite(d.centerLat))
                    .slice(0, 256).map(d => ({index: d.index, confidence: d.confidence,
                        centerLon: d.centerLon, centerLat: d.centerLat, firstLon: d.lon1, firstLat: d.lat1,
                        secondLon: d.lon2, secondLat: d.lat2}))
                root._resultCount = points.length
                MagTwinSession.publish("detection", {data: dataPath, detections: points})
            } else {
                root._detectError = errorString
            }
            root._pushDetection()
        }
    }

    function _surveyResetScript(keep = false) {
        const vector = SimpleTest.surveyMode === MagSurveySettings.Vector
        return "window.maglabOffline.resetSurvey(" + _generation + "," + vector + "," + keep + ")"
    }

    function _resetSurvey(keep = false) {
        // Dispatch the tail in the old generation before taking its reference image.
        if (keep && _ready && webLoader.item && _samples.length) {
            webLoader.item.runJavaScript("window.maglabOffline.appendSamples(" + _generation
                                         + "," + JSON.stringify(_samples) + ")")
        }
        _completedFile = ""
        _resultCount = -1
        _detectError = ""
        _pushDetection()
        ++_generation
        _samples = []
        _batchPending = false
        if (_ready && webLoader.item) {
            webLoader.item.runJavaScript(_surveyResetScript(keep))
        }
    }

    Connections {
        target: SimpleTest
        function onUdpStatusChanged() { root._sendSurveySettings() }
        function onSaveFlagChanged() {
            if (SimpleTest.saveFlag) {
                MagTwinSession.beginSurvey(SimpleTest.recordingFile)
                root._resetSurvey(root._keepPrevious)
                root._keepPrevious = true
            } else {
                root._completedFile = SimpleTest.recordingFile
            }
            root._pushDetection()
            root._sendSurveySettings()
        }
        function onDataUpdated() {
            if (!root.active || (!root.presenting && !SimpleTest.saveFlag)) {
                return
            }
            const vector = SimpleTest.surveyMode === MagSurveySettings.Vector
            if (root._samples.length >= 512) {
                root._samples.splice(0, 128)
            }
            root._samples.push({
                recorded: SimpleTest.saveFlag,
                seq: SimpleTest.sampleCount,
                ms: SimpleTest.lastSampleMs,
                vector: vector,
                a: SimpleTest.scalar1,
                b: SimpleTest.scalar2,
                fix: SimpleTest.sampleFix,
                sensorTime: SimpleTest.sensorTime,
                roll: SimpleTest.roll, pitch: SimpleTest.pitch, yaw: SimpleTest.yaw,
                axes: vector ? [SimpleTest.fg1x, SimpleTest.fg1y, SimpleTest.fg1z,
                                SimpleTest.fg2x, SimpleTest.fg2y, SimpleTest.fg2z] : null,
                lon: SimpleTest.longitude,
                lat: SimpleTest.latitude,
                alt: SimpleTest.altitude
            })
        }
    }

    Timer {
        interval: root.presenting ? 25 : 100
        repeat: true
        running: root._ready && root.active
        onTriggered: {
            if (root._batchPending || !root._samples.length || !webLoader.item) {
                return
            }
            const generation = root._generation
            const batch = root._samples.splice(0, 128)
            root._batchPending = true
            webLoader.item.runJavaScript("window.maglabOffline.appendSamples(" + generation + ","
                                         + JSON.stringify(batch) + ")", function() {
                if (root && generation === root._generation) {
                    root._batchPending = false
                }
            })
        }
    }

    OfflineVehicleTelemetry {
        id: telemetry
        vehicle: root._connected ? root._vehicle : null
    }

    // Coalesce the independent coordinate and attitude Facts into one snapshot.
    // Keep at most one periodic update in flight when WebEngine is busy.
    Timer {
        interval: 50
        repeat: true
        running: root._ready && root.presenting && !!root._vehicle
        onTriggered: if (!root._pending) root._pushVehicle()
    }

    function _pushVehicle() {
        if (!presenting || !_ready || !webLoader.item) {
            return
        }
        const v = _vehicle
        const coord = v ? v.coordinate : null
        const valid = !!(coord && coord.isValid && _connected && telemetry.vehicle === v && telemetry.poseFresh())
        const sample = {
            session: _session,
            ms: Date.now(), source: telemetry.source(),
            airframe: telemetry.isQuadPlane() ? "Q3000" : "UAV_Upright",
            vtolState: telemetry.vtolState(),
            home: v && v.homePosition.isValid ? [v.homePosition.longitude, v.homePosition.latitude, v.homePosition.altitude] : null,
            agl: valid && v.altitudeAboveTerr ? v.altitudeAboveTerr.rawValue : null,
            relative: valid && v.altitudeRelative ? v.altitudeRelative.rawValue : null,
            speed: valid && v.groundSpeed ? v.groundSpeed.rawValue : null,
            id: v ? v.id : null,
            connected: _connected,
            armed: !!(v && v.armed),
            flying: !!(v && v.flying),
            lon: valid ? coord.longitude : null,
            lat: valid ? coord.latitude : null,
            alt: valid && v.altitudeAMSL ? v.altitudeAMSL.rawValue : null,
            heading: valid && v.heading ? v.heading.rawValue : null,
            pitch: valid && v.pitch ? v.pitch.rawValue : null,
            roll: valid && v.roll ? v.roll.rawValue : null
        }
        _pending = true
        webLoader.item.runJavaScript("window.maglabOffline && window.maglabOffline.setTelemetry("
                                     + JSON.stringify(sample) + ")", function() {
            if (root && root._session === sample.session) {
                root._pending = false
            }
        })
    }

    function _centerVehicle() {
        if (presenting && _ready && webLoader.item) {
            webLoader.item.runJavaScript("window.maglabOffline && window.maglabOffline.centerVehicle()")
        }
    }

    function _setFollowVehicle(enabled) {
        if (presenting && _ready && webLoader.item) {
            webLoader.item.runJavaScript("window.maglabOffline && window.maglabOffline.setFollowVehicle(" + JSON.stringify(enabled) + ")")
        }
    }

    function _pushMagneticPoints() {
        if (!presenting || !_ready || !webLoader.item) {
            return
        }
        webLoader.item.runJavaScript(
            "window.maglabAmap && window.maglabAmap.setMagneticPointsWgs84(" +
            JSON.stringify(root.magneticPoints) + ");")
    }

    function _pushRoute() {
        if (!presenting || !_ready || !webLoader.item) {
            return
        }
        var points = []
        function appendPoint(coordinate, altitude, sequence, altitudeFrame, rawAltitude) {
            if (!coordinate || !coordinate.isValid) {
                return
            }
            var last = points.length > 0 ? points[points.length - 1] : null
            if (last && Math.abs(last.lon - coordinate.longitude) < 1e-9 &&
                    Math.abs(last.lat - coordinate.latitude) < 1e-9) {
                return
            }
            points.push({
                lon: coordinate.longitude,
                lat: coordinate.latitude,
                alt: altitude,
                seq: sequence,
                frame: altitudeFrame,
                rawAlt: rawAltitude
            })
        }
        // Start the 3D path at Home so a single-waypoint mission still has a
        // visible line and the vehicle can be seen relative to the route.
        var homeItem = root.visualItems && root.visualItems.count ? root.visualItems.get(0) : null
        if (homeItem) {
            appendPoint(homeItem.coordinate,
                        homeItem.amslEntryAlt !== undefined ? homeItem.amslEntryAlt : homeItem.coordinate.altitude,
                        0,
                        homeItem.altitudeFrame,
                        homeItem.altitude ? homeItem.altitude.rawValue : homeItem.amslEntryAlt)
        }
        for (var i = 1; root.visualItems && i < root.visualItems.count; ++i) {
            var item = root.visualItems.get(i)
            if (!item) {
                continue
            }
            // Survey/Corridor/Structure items expose their generated path as
            // FlightPathSegment objects instead of one coordinate per item.
            var segments = item.flightPathSegments
            if (segments && segments.count > 0) {
                for (var j = 0; j < segments.count; ++j) {
                    var segment = segments.get(j)
                    appendPoint(segment.coordinate1, segment.coord1AMSLAlt, i)
                    appendPoint(segment.coordinate2, segment.coord2AMSLAlt, i)
                }
                continue
            }
            if (!item.specifiesCoordinate || item.isStandaloneCoordinate) {
                continue
            }
            appendPoint(item.coordinate, item.amslEntryAlt, i,
                        item.altitudeFrame,
                        item.altitude ? item.altitude.rawValue : item.amslEntryAlt)
        }
        webLoader.item.runJavaScript(
            "window.maglabAmap && window.maglabAmap.setRouteWgs84(" + JSON.stringify(points) + ");")
        _pushCurrentWaypoint()
    }

    function _pushCurrentWaypoint() {
        if (!presenting || !_ready || !webLoader.item) {
            return
        }
        const index = _vehicle && _vehicle.missionItemIndex ? _vehicle.missionItemIndex.rawValue : -1
        webLoader.item.runJavaScript(
            "window.maglabAmap && window.maglabAmap.setCurrentWaypoint(" + (Number.isFinite(index) ? index : -1) + ");")
    }

    Connections {
        target: root.visualItems
        function onCountChanged() { root._pushRoute() }
    }

    onPlanControllerChanged: _pushRoute()

    onMagneticPointsChanged: _pushMagneticPoints()

    Connections {
        target: root.planController ? root.planController.missionController : null
        function onNewItemsFromVehicle() { root._pushRoute() }
        function onVisualItemsReset() { root._pushRoute() }
        function onComplexMissionItemsChanged() { root._pushRoute() }
        function onCurrentMissionIndexChanged() { root._pushCurrentWaypoint() }
    }

    on_VehicleChanged: {
        ++_session
        _resetSurvey()
        vehicleAgl = NaN
        _pushVehicle()
        _pushRoute()
    }

    on_ConnectedChanged: {
        if (!_connected) {
            vehicleAgl = NaN
            _pushVehicle()
        }
    }

    Connections {
        target: root._vehicle ? root._vehicle.missionItemIndex : null
        function onValueChanged() { root._pushCurrentWaypoint() }
    }

    onFollowVehicleChanged: _setFollowVehicle(followVehicle)

    Loader {
        id: webLoader
        anchors.fill: parent
        active: root.active && root.pageUrl.length > 0
        asynchronous: false
        sourceComponent: WebEngineView {
            anchors.fill: parent
            url: root.pageUrl
            backgroundColor: "#071923"
            settings.webGLEnabled: true
            // Scene zoom belongs to the Three.js camera only.
            onZoomFactorChanged: if (Math.abs(zoomFactor - 1) > 0.001) zoomFactor = 1
            onLoadingChanged: function(loadRequest) {
                const epoch = ++root._pageEpoch
                root._ready = false
                root._pending = false
                root._batchPending = false
                root.vehicleAgl = NaN
                root.displayFrame = ({})
                if (loadRequest.status === WebEngineView.LoadSucceededStatus) {
                    runJavaScript("!!window.maglabOffline", function(ready) {
                        if (!root || !ready || root._pageEpoch !== epoch || !webLoader.item) {
                            return
                        }
                        root._ready = true
                        root._sendCameraFov()
                        root._sendViewport()
                        root.statusText = qsTr("离线 Three.js 3D")
                        runJavaScript(root._surveyResetScript())
                        root._sendSurveySettings()
                        if (SimpleTest.saveFlag) MagTwinSession.beginSurvey(SimpleTest.recordingFile)
                        root._pushEvidence()
                        root._pushDetection()
                        root._pushVehicle()
                        root._pushRoute()
                        root._pushMagneticPoints()
                        runJavaScript("window.maglabOffline.ready();window.maglabOffline.setActive(" + root.presenting + ")")
                    })
                } else if (loadRequest.status === WebEngineView.LoadFailedStatus) {
                    root.statusText = qsTr("离线 Three.js 页面加载失败")
                }
            }
            onJavaScriptConsoleMessage: function(level, message, lineNumber, sourceID) {
                if (message === "MAGTWIN_DETECT") {
                    if (!root._ready || !root.presenting || detector.busy || !detector.libtorchAvailable ||
                        !/^qrc:\/+amap\/offline\/MagTwinScene\.js$/.test(sourceID) ||
                        SimpleTest.saveFlag || !root._completedFile || root._completedFile !== SimpleTest.recordingFile ||
                        root._completedFile !== MagTwinSession.evidence.raw) return
                    detector.runGeneration = root._generation
                    root._detectError = ""
                    detector.runForRecording(root._completedFile)
                    root._pushDetection()
                    return
                }
                if (["MAGTWIN_RECORD:start", "MAGTWIN_RECORD:keep", "MAGTWIN_RECORD:stop"].includes(message)) {
                    if (!root._ready || !root.presenting ||
                        !/^qrc:\/+amap\/offline\/MagTwinScene\.js$/.test(sourceID)) return
                    const start = !message.endsWith(":stop")
                    if (start !== SimpleTest.saveFlag) {
                        if (start) {
                            root._keepPrevious = message.endsWith(":keep")
                            SimpleTest.saveStart()
                            root._keepPrevious = true
                        } else SimpleTest.saveStop()
                    }
                    root._sendSurveySettings(start !== SimpleTest.saveFlag ? SimpleTest.errorString : "")
                    return
                }
                if (message.startsWith("MAGTWIN_REVIEW:")) {
                    if (!root._ready || !root.presenting || message.length > 4096 ||
                        !/^qrc:\/+amap\/offline\/MagTwinReview\.js$/.test(sourceID)) return
                    try { MagTwinSession.review(JSON.parse(message.slice(15))) }
                    catch (error) { console.warn("Invalid review", error) }
                    return
                }
                if (message.startsWith("MAGTWIN_HUD:")) {
                    try { root.displayFrame = JSON.parse(message.slice(12)) }
                    catch (error) { console.warn("Invalid 3D status", error) }
                    return
                }
                if (message.indexOf("MAGLAB_COORD:") === 0) {
                    var parts = message.substring("MAGLAB_COORD:".length).split(",")
                    if (parts.length === 2) {
                        root.coordinateClicked(Number(parts[0]), Number(parts[1]))
                    }
                    return
                }
                if (message.indexOf("MAGLAB_FOLLOW:") === 0) {
                    root.followVehicle = message.substring("MAGLAB_FOLLOW:".length) === "true"
                    return
                }
                if (message.indexOf("MAGLAB_AGL:") === 0) {
                    root.vehicleAgl = Number(message.substring("MAGLAB_AGL:".length))
                    return
                }
                if (message.indexOf("MAGLAB_SCALE:") === 0) {
                    root.metersPerPixel = Number(message.substring("MAGLAB_SCALE:".length))
                    return
                }
                console.log("Offline3D:", level, message, lineNumber, sourceID)
            }
        }
    }

    QGCLabel {
        anchors.centerIn: parent
        visible: !webLoader.active || webLoader.status !== Loader.Ready
        text: root.statusText
        color: "#dbeafe"
        font.pixelSize: 16
    }
}
