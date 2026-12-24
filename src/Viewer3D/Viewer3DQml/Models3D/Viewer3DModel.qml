pragma ComponentBehavior: Bound

import QtQuick

import QGroundControl

Item {
    id: topView

    objectName: "viewer3DView"

    property real topOverlayInset: 0
    property var planMasterController: null
    readonly property int _map3DMode: QGroundControl.settingsManager.viewer3DSettings.map3DMode.rawValue
    readonly property bool _offlineEnabled: _map3DMode === 3
    readonly property var _terrainMapView: _offlineEnabled ? offlineLoader.item : nativeLoader.item?._terrainMapView ?? null
    readonly property bool videoRequested: _offlineEnabled && !!offlineLoader.item && offlineLoader.item.videoRequested
    readonly property bool followVehicle: _terrainMapView ? _terrainMapView.followVehicle : false

    function centerVehicle() {
        if (_terrainMapView) {
            _terrainMapView._centerVehicle()
        }
    }

    readonly property real vehicleAgl: _terrainMapView ? _terrainMapView.vehicleAgl : NaN
    readonly property real metersPerPixel: _terrainMapView ? _terrainMapView.metersPerPixel : NaN

    function setFollowVehicle(enabled) {
        if (_offlineEnabled && _terrainMapView) {
            _terrainMapView._setFollowVehicle(enabled)
        } else if (_terrainMapView) {
            _terrainMapView.followVehicle = enabled
        }
    }

    // Creating a native View3D under WebEngine would also instantiate its terrain,
    // camera input handlers and per-vehicle mission controllers.
    readonly property var cameraController: nativeLoader.item?.cameraController ?? null
    Loader {
        id: nativeLoader
        anchors.fill: parent
        active: !topView._offlineEnabled
        sourceComponent: NativeViewer3D {
            topOverlayInset: topView.topOverlayInset
            planMasterController: topView.planMasterController
        }
    }

    Loader {
        id: offlineLoader
        anchors.fill: parent
        active: topView._offlineEnabled
        z: 7
        source: active ? "qrc:/qml/QGroundControl/Viewer3D/Viewer3DQml/Models3D/OfflineView.qml" : ""
        onLoaded: {
            if (item) {
                item.toolbarInset = Qt.binding(function() { return topView.topOverlayInset })
                item.active = true
                item.planController = topView.planMasterController
                item._pushRoute()
            }
        }
        onStatusChanged: {
            if (status === Loader.Error) {
                console.log("Offline Three.js view failed to load")
            }
        }
    }
}
