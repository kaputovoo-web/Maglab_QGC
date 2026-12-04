import QtQuick
import QtWebEngine

import QGroundControl
import QGroundControl.Controls

/// Optional online AMap 3D backend. It is created only while the user has
/// selected AMap in Settings → Maps → 3D Map.
Item {
    id: root

    property bool active: false
    property var planController: null
    property var magneticPoints: []
    property bool followVehicle: false
    property real vehicleAgl: NaN
    property real metersPerPixel: NaN
    signal coordinateClicked(real lon, real lat)
    property string statusText: qsTr("高德 3D 未启动")
    readonly property var visualItems: planController ? planController.missionController.visualItems : null

    readonly property string apiKey: QGroundControl.settingsManager.viewer3DSettings.amapKey.rawValue
    readonly property string securityCode: QGroundControl.settingsManager.viewer3DSettings.amapSecurityCode.rawValue
    readonly property string pageUrl: {
        if (apiKey.length === 0) {
            return ""
        }
        var url = "qrc:///amap/index.html?key=" + encodeURIComponent(apiKey)
        if (securityCode.length > 0) {
            url += "&security=" + encodeURIComponent(securityCode)
        }
        url += "&zoom=" + encodeURIComponent(QGroundControl.flightMapZoom)
        url += "&heightScale=" + encodeURIComponent(
                    QGroundControl.settingsManager.viewer3DSettings.amapTerrainScale.rawValue)
        url += "&terrainOpacity=" + encodeURIComponent(
                    QGroundControl.settingsManager.viewer3DSettings.amapTerrainOpacity.rawValue)
        url += "&terrainMode=" + encodeURIComponent(
                    QGroundControl.settingsManager.viewer3DSettings.amapTerrainMode.rawValue)
        url += "&demVerticalOffset=" + encodeURIComponent(
                    QGroundControl.settingsManager.viewer3DSettings.amapDemVerticalOffset.rawValue)
        url += "&followHeading=" + encodeURIComponent(
                    QGroundControl.settingsManager.viewer3DSettings.amapFollowHeading.rawValue)
        url += "&tiandituKey=" + encodeURIComponent(
                    QGroundControl.settingsManager.viewer3DSettings.amapTiandituKey.rawValue)
        var videoSettings = QGroundControl.settingsManager.videoSettings
        url += "&fovVisible=" + encodeURIComponent(videoSettings.cameraFovVisible.rawValue)
        url += "&fovVertical=" + encodeURIComponent(videoSettings.cameraFovVertical.rawValue)
        url += "&fovHorizontal=" + encodeURIComponent(videoSettings.cameraFovHorizontal.rawValue)
        url += "&fovOpacity=" + encodeURIComponent(videoSettings.cameraFovOpacity.rawValue)
        return url
    }

    readonly property var _vehicle: QGroundControl.multiVehicleManager.activeVehicle

    function _pushVehicle() {
        if (!webLoader.item || !root._vehicle) {
            return
        }
        var coordinate = root._vehicle.coordinate
        var heading = root._vehicle.heading ? root._vehicle.heading.rawValue : 0
        var pitch = root._vehicle.pitch ? root._vehicle.pitch.rawValue : 0
        var roll = root._vehicle.roll ? root._vehicle.roll.rawValue : 0
        var altitude = root._vehicle.altitudeAMSL ? root._vehicle.altitudeAMSL.rawValue : coordinate.altitude
        if (!coordinate || !coordinate.isValid) {
            root.vehicleAgl = NaN
            return
        }
        webLoader.item.runJavaScript(
            "window.maglabAmap && window.maglabAmap.setVehicleWgs84(" +
            coordinate.longitude + "," + coordinate.latitude + "," +
            altitude + "," + heading + "," + pitch + "," + roll + ");")
    }

    function _centerVehicle() {
        if (!webLoader.item || !root._vehicle) {
            return
        }
        var coordinate = root._vehicle.coordinate
        if (!coordinate || !coordinate.isValid) {
            return
        }
        var heading = root._vehicle.heading ? root._vehicle.heading.rawValue : 0
        var pitch = root._vehicle.pitch ? root._vehicle.pitch.rawValue : 0
        var roll = root._vehicle.roll ? root._vehicle.roll.rawValue : 0
        var altitude = root._vehicle.altitudeAMSL ? root._vehicle.altitudeAMSL.rawValue : coordinate.altitude
        // Push the current coordinate before centering. This also works when
        // the map page was reloaded and lastVehicle is still null.
        webLoader.item.runJavaScript(
            "window.maglabAmap && window.maglabAmap.setVehicleWgs84(" +
            coordinate.longitude + "," + coordinate.latitude + "," +
            altitude + "," + heading + "," + pitch + "," + roll + ");" +
            "window.maglabAmap && window.maglabAmap.centerVehicle();")
    }

    function _setFollowVehicle(enabled) {
        if (webLoader.item) {
            webLoader.item.runJavaScript("window.maglabAmap && window.maglabAmap.setFollowVehicle(" + (enabled ? "true" : "false") + ");")
        }
    }

    function _pushMagneticPoints() {
        if (!webLoader.item) {
            return
        }
        webLoader.item.runJavaScript(
            "window.maglabAmap && window.maglabAmap.setMagneticPointsWgs84(" +
            JSON.stringify(root.magneticPoints) + ");")
    }

    function _pushRoute() {
        if (!webLoader.item || !root.visualItems) {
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
        var homeItem = root.visualItems.get(0)
        if (homeItem) {
            appendPoint(homeItem.coordinate,
                        homeItem.amslEntryAlt !== undefined ? homeItem.amslEntryAlt : homeItem.coordinate.altitude,
                        0,
                        homeItem.altitudeFrame,
                        homeItem.altitude ? homeItem.altitude.rawValue : homeItem.amslEntryAlt)
        }
        for (var i = 1; i < root.visualItems.count; ++i) {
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
        if (points.length < 2) {
            return
        }
        webLoader.item.runJavaScript(
            "window.maglabAmap && window.maglabAmap.setRouteWgs84(" + JSON.stringify(points) + ");")
        _pushCurrentWaypoint()
    }

    function _pushCurrentWaypoint() {
        if (!webLoader.item) {
            return
        }
        var index = -1
        if (root._vehicle && root._vehicle.missionItemIndex) {
            index = root._vehicle.missionItemIndex.rawValue
        }
        webLoader.item.runJavaScript(
            "window.maglabAmap && window.maglabAmap.setCurrentWaypoint(" + index + ");")
    }

    Connections {
        target: root.visualItems
        function onCountChanged() { root._pushRoute() }
    }

    onPlanControllerChanged: {
        _pushRoute()
        _pushCurrentWaypoint()
        _pushVehicle()
    }

    onMagneticPointsChanged: _pushMagneticPoints()

    Connections {
        target: root.planController ? root.planController.missionController : null
        function onNewItemsFromVehicle() { root._pushRoute() }
        function onVisualItemsReset() { root._pushRoute() }
        function onComplexMissionItemsChanged() { root._pushRoute() }
        function onCurrentMissionIndexChanged() { root._pushCurrentWaypoint() }
    }

    Connections {
        target: root._vehicle
        function onCoordinateChanged() { root._pushVehicle() }
    }

    Connections {
        target: root._vehicle ? root._vehicle.heading : null
        function onValueChanged() { root._pushVehicle() }
    }

    Connections {
        target: root._vehicle ? root._vehicle.pitch : null
        function onValueChanged() { root._pushVehicle() }
    }

    Connections {
        target: root._vehicle ? root._vehicle.roll : null
        function onValueChanged() { root._pushVehicle() }
    }

    Connections {
        target: root._vehicle ? root._vehicle.altitudeAMSL : null
        function onValueChanged() { root._pushVehicle() }
    }

    Connections {
        target: QGroundControl.multiVehicleManager
        function onActiveVehicleChanged() {
            root._pushVehicle()
            root._pushCurrentWaypoint()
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
            settings.webGLEnabled: true
            onLoadingChanged: function(loadRequest) {
                if (loadRequest.status === WebEngineView.LoadSucceededStatus) {
                    root.statusText = qsTr("高德 3D 在线地图")
                    root._pushRoute()
                    root._pushCurrentWaypoint()
                    root._pushMagneticPoints()
                    root._pushVehicle()
                    root._setFollowVehicle(root.followVehicle)
                } else if (loadRequest.status === WebEngineView.LoadFailedStatus) {
                    root.statusText = qsTr("高德 3D 页面加载失败")
                }
            }
            onJavaScriptConsoleMessage: function(level, message, lineNumber, sourceID) {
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
                console.log("AMap:", level, message, lineNumber, sourceID)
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
