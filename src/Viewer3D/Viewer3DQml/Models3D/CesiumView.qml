import QtQuick
import QtQuick.Controls
import QtWebEngine

import QGroundControl
import QGroundControl.Controls

/// Optional CesiumJS backend. It is only instantiated while active so the
/// normal Qt Quick 3D scene and the rest of QGC keep their existing lifecycle.
Item {
    id: root

    property bool active: false
    property string statusText: qsTr("Cesium 3D 未启动")
    readonly property string mapPath: QGroundControl.settingsManager.viewer3DSettings.cesiumMapPath.rawValue
    readonly property string mapUrl: mapPath.length > 0 ? ("file://" + encodeURI(mapPath)) : ""
    readonly property string cesiumUrl: QGCViewer3DManager.cesiumIndexUrl.toString()

    Loader {
        id: webLoader
        anchors.fill: parent
        active: root.active
        asynchronous: false
        sourceComponent: WebEngineView {
            anchors.fill: parent
            url: root.mapUrl.length > 0
                 ? root.cesiumUrl + "?map=" + encodeURIComponent(root.mapUrl)
                 : root.cesiumUrl
            settings.webGLEnabled: true
            settings.localContentCanAccessFileUrls: true
            onLoadingChanged: function(loadRequest) {
                if (loadRequest.status === WebEngineView.LoadStartedStatus) {
                    root.statusText = qsTr("正在加载 Cesium…")
                } else if (loadRequest.status === WebEngineView.LoadSucceededStatus) {
                    root.statusText = qsTr("Cesium 本地视图")
                } else if (loadRequest.status === WebEngineView.LoadFailedStatus) {
                    root.statusText = qsTr("Cesium 加载失败")
                }
            }
            onJavaScriptConsoleMessage: function(level, message, lineNumber, sourceID) {
                console.log("Cesium:", level, message, lineNumber, sourceID)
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
