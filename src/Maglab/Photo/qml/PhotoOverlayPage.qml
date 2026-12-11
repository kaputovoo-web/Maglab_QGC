import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtPositioning

import QGC
import QGroundControl
import QGroundControl.Controls

/// Photo / magnetic-map overlay workspace.
/// The page is intentionally split into a compact source/calibration editor
/// and a large interactive preview, instead of a long form that pushes the
/// result off screen.
Rectangle {
    id: root
    color: "#F6F9FC"

    QGCPalette { id: qgcPal; colorGroupEnabled: true }

    readonly property var sensor: SimpleTest
    readonly property var videoManager: QGroundControl.videoManager
    readonly property string sessionName: MissionArchiveManager.currentSessionName
    readonly property color _ink: "#102A43"
    readonly property color _muted: "#627D98"
    readonly property color _line: "#D9E2EC"
    readonly property color _teal: "#008C9E"
    readonly property color _soft: "#F1F5F9"
    readonly property real _gap: ScreenTools.defaultFontPixelWidth * 0.8
    readonly property real _pad: ScreenTools.defaultFontPixelWidth * 0.9
    readonly property real _radius: ScreenTools.defaultFontPixelWidth * 0.8
    readonly property bool _narrow: width < 900

    property var photoModel: []
    property var photoDisplayModel: []
    property var mapModel: []
    property var dataModel: []
    property int photoIndex: -1
    property int mapIndex: -1
    property int dataIndex: -1
    property string importedPhoto: ""
    property string importedMap: ""
    property string importedData: ""
    property string importedBundle: ""
    property string captureStatus: ""
    property bool capturePending: false
    property bool aglUserEdited: false
    property string overlayCoordinateText: ""
    property string mapCoordinateText: ""
    property var selectedCoordinate: QtPositioning.coordinate()
    property real surveyWidth: 20
    property real surveyHeight: 20
    property real surveySpacing: 5
    property var surveyGeoPolygon: []
    property var surveyImagePolygon: []
    property var surveyImageRouteLines: []
    readonly property var mapGeo: selectedMap() !== "" ? overlay.mapGeoInfo(selectedMap()) : ({})
    // Photo overlay is always built from magnetic-survey data. Existing map
    // images are intentionally not offered here.
    property int previewMode: 0
    property int mapSourceMode: 1
    property bool planningEnabled: false // top-level gate: allow plan controls
    property bool planningActive: false  // preview switch: live center following
    property bool planningPlanCreated: false
    property bool keepPlanOverlay: false
    property bool rangeSelectionEnabled: false
    property string manualMinValue: ""
    property string manualMaxValue: ""

    PhotoOverlayController { id: overlay }
    Handle { id: mapGenerator }

    Component.onCompleted: { refreshLists(); Qt.callLater(applyPhotoAgl) }
    onVisibleChanged: if (visible) { refreshLists(); Qt.callLater(applyPhotoAgl) }
    onPreviewModeChanged: updateSurveyPreview()

    function refreshLists() {
        photoModel = MagLabPaths.photoFiles().filter(function(path) {
            return overlay.hasPhotoSidecar(path)
        })
        photoDisplayModel = photoModel.map(function(path) {
            var parts = String(path).split(/[\\/]/)
            var file = parts.length > 0 ? parts[parts.length - 1] : path
            var folder = parts.length > 1 ? parts[parts.length - 2] : ""
            return { name: folder.length > 0 ? folder + "/" + file : file, path: path }
        })
        mapModel = MagLabPaths.magMapFiles().filter(function(path) {
            return overlay.hasMagSidecar(path)
        })
        dataModel = MagLabPaths.surveyFiles()
        if (photoIndex < 0 && photoModel.length > 0) photoIndex = 0
        if (mapIndex < 0 && mapModel.length > 0) mapIndex = 0
        if (dataIndex < 0 && dataModel.length > 0) dataIndex = 0
    }

    function selectedPhoto() {
        if (importedPhoto.length > 0) return importedPhoto
        return photoIndex >= 0 && photoIndex < photoModel.length ? photoModel[photoIndex] : ""
    }
    function selectedData() {
        if (importedData.length > 0) return importedData
        return dataIndex >= 0 && dataIndex < dataModel.length ? dataModel[dataIndex].path : ""
    }
    function selectedMap() {
        // Existing map-image selection is intentionally not offered here.
        // A map is created from the selected magnetic-survey data.
        return importedMap
    }

    function applyPhotoAgl() {
        if (aglUserEdited) return
        const photo = selectedPhoto()
        if (photo === "") return
        // The third sidecar line is the camera altitude. The calibration UI
        // starts from this value, but a manual edit always wins.
        const value = overlay.readPhotoHeight(photo)
        if (isFinite(value) && value > 0) {
            overlay.heightAGL = value
            captureStatus = qsTr("AGL 已按照片高程初始化为：%1 m").arg(value.toFixed(2))
        }
    }

    function generateFromData() {
        if (selectedPhoto() === "") { captureStatus = qsTr("请先选择照片"); return }
        if (selectedData() === "") { captureStatus = qsTr("请先选择磁测数据"); return }
        mapSourceMode = 1
        captureStatus = qsTr("正在从数据生成磁图…")
        mapGenerator.selectSource(selectedData())
        mapGenerator.generate()
    }

    function generateSelected() {
        if (selectedPhoto() === "" || selectedMap() === "") {
            captureStatus = qsTr("请先选择照片和磁图")
            return
        }
        const minValue = parseFloat(manualMinValue)
        const maxValue = parseFloat(manualMaxValue)
        if (isFinite(minValue) && isFinite(maxValue) && maxValue > minValue) {
            overlay.generate(selectedPhoto(), selectedMap(), minValue, maxValue, selectedData())
        } else {
            overlay.generate(selectedPhoto(), selectedMap(), NaN, NaN, selectedData())
        }
    }

    function oneClickGenerate() {
        const photo = selectedPhoto()
        if (photo === "") { captureStatus = qsTr("请先选择照片"); return }
        if (mapSourceMode === 1) {
            if (selectedData() !== "") {
                generateFromData()
            } else {
                captureStatus = qsTr("请先选择磁测数据")
            }
            return
        }
        if (selectedData() !== "") {
            generateFromData()
            return
        }
        captureStatus = qsTr("请先选择磁测数据；照片叠加只从磁测数据生成磁图")
    }

    function importBundle(file) {
        const bundle = overlay.loadBundle(file)
        if (!bundle.ok) { captureStatus = bundle.error || qsTr("任务包导入失败"); return }
        importedBundle = file
        importedPhoto = bundle.photo || ""
        importedMap = bundle.map || ""
        importedData = bundle.survey || ""
        captureStatus = qsTr("任务包已导入")
        if (importedMap !== "") {
            if (bundle.hasRange) overlay.generate(importedPhoto, importedMap, bundle.minValue, bundle.maxValue, selectedData())
            else overlay.generate(importedPhoto, importedMap, NaN, NaN, selectedData())
        } else if (importedData !== "") {
            mapGenerator.selectSource(importedData)
            mapGenerator.generate()
        } else {
            captureStatus = qsTr("任务包没有磁图或磁测数据")
        }
    }

    function capturePhoto() {
        if (!videoManager.hasVideo || capturePending) return
        const vehicle = QGroundControl.multiVehicleManager.activeVehicle
        if (!vehicle || !vehicle.coordinate || !vehicle.coordinate.isValid) {
            captureStatus = qsTr("未连接无人机或无人机定位无效，无法记录照片位姿")
            return
        }
        capturePending = true
        captureStatus = qsTr("正在拍摄照片…")
        captureTimer.restart()
        const stamp = Qt.formatDateTime(new Date(), "HHmmss_zzz")
        const path = MagLabPaths.photoDir() + "/" + sessionName + "_photo_" + stamp + ".jpg"
        const altitude = vehicle.altitudeAMSL && isFinite(vehicle.altitudeAMSL.rawValue)
                       ? vehicle.altitudeAMSL.rawValue
                       : vehicle.coordinate.altitude
        const sidecar = overlay.writeSidecar(path,
                                             vehicle.coordinate.longitude,
                                             vehicle.coordinate.latitude,
                                             altitude,
                                             vehicle.roll.rawValue,
                                             vehicle.pitch.rawValue,
                                             vehicle.heading.rawValue)
        if (!sidecar) {
            capturePending = false
            captureTimer.stop()
            captureStatus = qsTr("位姿记录失败，未开始截图")
            return
        }
        captureStatus = qsTr("正在从 RTSP 视频流截图…")
        videoManager.grabImage(path)
    }

    function _rectanglePolygon(center, width, height) {
        if (!center || !center.isValid || !(width > 0) || !(height > 0)) return []
        const north = center.atDistanceAndAzimuth(height / 2, 0)
        const south = center.atDistanceAndAzimuth(height / 2, 180)
        return [
            north.atDistanceAndAzimuth(width / 2, -90), // NW
            north.atDistanceAndAzimuth(width / 2,  90), // NE
            south.atDistanceAndAzimuth(width / 2,  90), // SE
            south.atDistanceAndAzimuth(width / 2, -90)  // SW
        ]
    }

    function updateSurveyPreview() {
        // Planning is performed by Plan View. Do not draw survey lines or a
        // bounding polygon inside the photo/magnetic-map image.
        surveyGeoPolygon = []
        surveyImagePolygon = []
        surveyImageRouteLines = []
    }

    function _setClickedCoordinate(geo, text) {
        if (geo && geo.valid) {
            selectedCoordinate = QtPositioning.coordinate(geo.lat, geo.lon)
            updateSurveyPreview()
            return true
        }
        selectedCoordinate = QtPositioning.coordinate()
        surveyGeoPolygon = []
        return false
    }

    function updateOverlayCoordinate(x, y, width, height) {
        if (selectedPhoto() === "") return
        const geo = overlay.pixelToGeo(selectedPhoto(), x, y)
        overlayCoordinateText = geo.valid
                ? qsTr("经度 %1   纬度 %2").arg(geo.lon.toFixed(7)).arg(geo.lat.toFixed(7))
                : qsTr("点击位置不在照片有效范围内")
        _setClickedCoordinate(geo, overlayCoordinateText)
    }
    function updateMapCoordinate(x, y, width, height) {
        if (selectedMap() === "") return
        const geo = overlay.mapPixelToGeo(selectedMap(), x, y)
        mapCoordinateText = geo.valid
                ? qsTr("经度 %1   纬度 %2").arg(geo.lon.toFixed(7)).arg(geo.lat.toFixed(7))
                : qsTr("无法计算该位置经纬度")
        _setClickedCoordinate(geo, mapCoordinateText)
    }

    function selectSurveyRegion(x1, y1, x2, y2, width, height) {
        const p1 = previewMode === 0
                ? overlay.pixelToGeo(selectedPhoto(), x1, y1)
                : overlay.mapPixelToGeo(selectedMap(), x1, y1)
        const p2 = previewMode === 0
                ? overlay.pixelToGeo(selectedPhoto(), x2, y2)
                : overlay.mapPixelToGeo(selectedMap(), x2, y2)
        if (!p1.valid || !p2.valid) {
            captureStatus = qsTr("框选区域不在有效经纬度范围内")
            return
        }
        const center = QtPositioning.coordinate((p1.lat + p2.lat) / 2,
                                                (p1.lon + p2.lon) / 2)
        const latSpan = Math.abs(p2.lat - p1.lat)
        const lonSpan = Math.abs(p2.lon - p1.lon)
        const midLatRad = center.latitude * Math.PI / 180
        surveyWidth = Math.max(1, lonSpan * 111320 * Math.cos(midLatRad))
        surveyHeight = Math.max(1, latSpan * 111320)
        const north = center.atDistanceAndAzimuth(surveyHeight / 2, 0)
        const south = center.atDistanceAndAzimuth(surveyHeight / 2, 180)
        surveyGeoPolygon = [
            north.atDistanceAndAzimuth(surveyWidth / 2, -90),
            north.atDistanceAndAzimuth(surveyWidth / 2,  90),
            south.atDistanceAndAzimuth(surveyWidth / 2,  90),
            south.atDistanceAndAzimuth(surveyWidth / 2, -90)
        ]
        var projected = []
        if (previewMode === 0 && selectedPhoto() !== "") {
            for (var i = 0; i < surveyGeoPolygon.length; ++i) {
                var pixel = overlay.geoToPixel(selectedPhoto(),
                                              surveyGeoPolygon[i].longitude,
                                              surveyGeoPolygon[i].latitude)
                if (!pixel.valid) { projected = []; break; }
                projected.push(Qt.point(pixel.x, pixel.y))
            }
        }
        surveyImagePolygon = projected.length >= 3
                ? projected
                : [Qt.point(x1, y1), Qt.point(x2, y1), Qt.point(x2, y2), Qt.point(x1, y2)]
        surveyImageRouteLines = []
        root.planningPlanCreated = true
        selectedCoordinate = center
        requestSurveyPlan()
    }

    function selectSurveyPolygon(points, imageWidth, imageHeight) {
        if (!points || points.length < 3) return
        var geoPoints = []
        var lonSum = 0
        var latSum = 0
        for (var i = 0; i < points.length; ++i) {
            const geo = overlay.pixelToGeo(selectedPhoto(), points[i].x, points[i].y)
            if (!geo.valid) {
                captureStatus = qsTr("框选区域不在有效经纬度范围内")
                return
            }
            const coordinate = QtPositioning.coordinate(geo.lat, geo.lon)
            geoPoints.push(coordinate)
            lonSum += geo.lon
            latSum += geo.lat
        }
        // Keep the exact drag geometry for the preview; do not round-trip it
        // through a geodesic rectangle, which was causing the box to jump.
        surveyImagePolygon = points.slice(0)
        surveyGeoPolygon = geoPoints
        selectedCoordinate = QtPositioning.coordinate(latSum / geoPoints.length,
                                                      lonSum / geoPoints.length)
        surveyWidth = Math.max(1, geoPoints[0].distanceTo(geoPoints[1]))
        surveyHeight = Math.max(1, geoPoints[1].distanceTo(geoPoints[2]))
        root.planningPlanCreated = true
        requestSurveyPlan()
    }

    function requestSurveyPlan() {
        if (!planningEnabled) {
            captureStatus = qsTr("请先开启航点规划，避免误触")
            root.planningActive = false
            return
        }
        if (!selectedCoordinate || !selectedCoordinate.isValid) {
            captureStatus = qsTr("请先在照片或磁图上点击一个有效位置")
            return
        }
        if (!(surveyWidth > 0) || !(surveyHeight > 0) || !(surveySpacing > 0)) {
            captureStatus = qsTr("扫测宽高和间距必须大于 0")
            return
        }
        const windowRef = (typeof mainWindow !== "undefined" && mainWindow)
                        ? mainWindow
                        : (typeof globals !== "undefined" ? globals.mainWindow : null)
        if (windowRef && typeof windowRef.createSurveyPlan === "function") {
            windowRef.createSurveyPlan(selectedCoordinate, surveyWidth, surveyHeight, surveySpacing,
                                       surveyGeoPolygon, keepPlanOverlay)
        } else {
            captureStatus = qsTr("无法打开航线规划页面")
        }
    }


    onSelectedCoordinateChanged: {
        if (root.planningEnabled && root.planningActive &&
                selectedCoordinate && selectedCoordinate.isValid) {
            const windowRef = (typeof mainWindow !== "undefined" && mainWindow)
                            ? mainWindow
                            : (typeof globals !== "undefined" ? globals.mainWindow : null)
            if (windowRef && typeof windowRef.updatePhotoPlanCenter === "function") {
                if (!root.planningPlanCreated) {
                    root.planningPlanCreated = true
                    root.requestSurveyPlan()
                } else {
                    windowRef.updatePhotoPlanCenter(selectedCoordinate, surveyGeoPolygon, keepPlanOverlay)
                }
            }
        }
    }

    Connections {
        target: videoManager
        function onScreenshotComplete(success, filename) {
            // Some pipelines (thermal + visible, or a late failure from a
            // second receiver) report false after the image has already been
            // written. Treat an existing file as success and finish once.
            const fileExists = filename && overlay.photoFileExists(filename)
            if (!success && !fileExists) {
                if (capturePending) {
                    capturePending = false
                    captureTimer.stop()
                    captureStatus = qsTr("截图失败，请检查视频流")
                }
                return
            }
            if (!capturePending && !fileExists) return
            capturePending = false
            captureTimer.stop()
            captureStatus = qsTr("照片已保存：%1").arg(filename)
            refreshLists()
            for (var i = 0; i < photoModel.length; ++i) {
                if (photoModel[i] === filename ||
                        String(photoModel[i]).endsWith("/" + filename) ||
                        String(photoModel[i]).endsWith("\\" + filename)) {
                    photoIndex = i
                    break
                }
            }
            applyPhotoAgl()
        }
    }

    Timer {
        id: captureTimer
        interval: 5000
        repeat: false
        onTriggered: {
            if (capturePending) {
                capturePending = false
                captureStatus = qsTr("拍摄超时，未收到截图完成通知")
            }
        }
    }
    Connections {
        target: overlay
        function onFinished(success) { if (success) refreshLists() }
    }
    Connections {
        target: mapGenerator
        function onGenerationFinished() {
            if (mapGenerator.magmapFilePath === "") return
            importedMap = mapGenerator.magmapFilePath
            mapSourceMode = 1
            captureStatus = qsTr("磁图已生成，正在叠加…")
            overlay.generate(selectedPhoto(), mapGenerator.magmapFilePath,
                             mapGenerator.mapMinValue, mapGenerator.mapMaxValue,
                             selectedData())
        }
        function onErrorStringChanged() {
            if (mapGenerator.errorString.length > 0) captureStatus = mapGenerator.errorString
        }
    }

    Timer {
        id: previewTimer
        interval: 360
        repeat: false
        onTriggered: {
            if (root.selectedPhoto() !== "" && root.selectedMap() !== "" &&
                    overlay.hasPreview && !overlay.busy) {
                root.generateSelected()
            }
        }
    }

    Connections {
        target: overlay
        function onSettingsChanged() {
            if (overlay.hasPreview && !overlay.busy) previewTimer.restart()
        }
    }

    component Card: Rectangle {
        id: card
        default property alias content: body.data
        property bool fillContent: false
        Layout.fillWidth: true
        implicitHeight: fillContent ? 0 : body.implicitHeight + root._pad * 2
        color: "#FFFFFF"
        radius: root._radius
        border.width: 1
        border.color: root._line
        ColumnLayout {
            id: body
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: root._pad
            height: card.fillContent ? parent.height - root._pad * 2 : implicitHeight
            spacing: root._gap
        }
    }
    component SectionTitle: ColumnLayout {
        property string title
        property string hint: ""
        Layout.fillWidth: true
        spacing: 2
        QGCLabel { text: title; color: root._ink; font.bold: true; font.pointSize: ScreenTools.mediumFontPointSize }
        QGCLabel {
            Layout.fillWidth: true
            visible: hint.length > 0
            text: hint
            color: root._muted
            wrapMode: Text.WordWrap
            font.pointSize: ScreenTools.smallFontPointSize
        }
    }
    component FieldLabel: QGCLabel {
        color: root._muted
        font.pointSize: ScreenTools.smallFontPointSize
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: root._pad
        spacing: root._gap

        // Header: one clear action strip.
        Card {
            RowLayout {
                Layout.fillWidth: true
                spacing: root._gap
                Rectangle { width: 8; height: 8; radius: 4; color: videoManager.hasVideo ? "#1E9E6A" : "#B7791F" }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1
                    QGCLabel { text: qsTr("照片与磁图叠加"); color: root._ink; font.bold: true; font.pointSize: ScreenTools.largeFontPointSize }
                    QGCLabel {
                        Layout.fillWidth: true
                        text: captureStatus.length > 0 ? captureStatus : qsTr("导入照片或任务包，自动关联位姿、航磁和磁图，然后生成带经纬度与色棒的叠加结果。")
                        color: root._muted
                        wrapMode: Text.WordWrap
                        font.pointSize: ScreenTools.smallFontPointSize * 0.88
                    }
                }
                QGCButton {
                    text: capturePending ? qsTr("拍摄中…") : qsTr("拍摄照片")
                    primary: true
                    enabled: videoManager.hasVideo && !overlay.busy && !capturePending
                    onClicked: capturePhoto()
                }
                QGCButton { text: qsTr("导入任务包"); onClicked: bundleDialog.openForLoad() }
                QGCButton { text: qsTr("刷新"); onClicked: refreshLists() }
                RowLayout {
                    spacing: 5
                    QGCLabel { text: qsTr("航点规划"); color: root._muted }
                    Switch {
                        checked: root.planningEnabled
                        onToggled: {
                            root.planningEnabled = checked
                            if (!checked) {
                                root.planningActive = false
                                root.planningPlanCreated = false
                                root.rangeSelectionEnabled = false
                                previewView.regionSelectionActive = false
                            }
                            previewView.regionSelectionActive = false
                            captureStatus = checked
                                    ? qsTr("航点规划已开启：可打开规划扫测")
                                    : qsTr("航点规划已关闭")
                        }
                    }
                    QGCCheckBox {
                        text: qsTr("上传后保留范围")
                        checked: root.keepPlanOverlay
                        onClicked: root.keepPlanOverlay = checked
                    }
                }
            }
        }

        GridLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            columns: root._narrow ? 1 : 2
            columnSpacing: root._gap
            rowSpacing: root._gap

            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: root._narrow ? -1 : 330
                Layout.maximumWidth: root._narrow ? Number.POSITIVE_INFINITY : 380
                spacing: root._gap

                Card {
                    SectionTitle { title: qsTr("数据来源"); hint: qsTr("自动匹配同任务文件；也可以手动选择。") }
                    GridLayout {
                        Layout.fillWidth: true
                        columns: 2
                        columnSpacing: root._gap
                        rowSpacing: root._gap * 0.45
                        FieldLabel { text: qsTr("照片") }
                        QGCComboBox {
                            Layout.fillWidth: true
                            model: photoDisplayModel
                            textRole: "name"
                            currentIndex: photoIndex
                            onActivated: (index) => {
                                importedPhoto = ""
                                photoIndex = index
                                applyPhotoAgl()
                            }
                        }
                        FieldLabel { text: qsTr("磁测数据") }
                        QGCComboBox {
                            Layout.fillWidth: true
                            model: dataModel
                            textRole: "name"
                            currentIndex: dataIndex
                            onActivated: (index) => {
                                importedData = ""
                                dataIndex = index
                                root.mapSourceMode = 1
                                root.importedMap = ""
                            }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: root._gap
                        QGCButton { Layout.fillWidth: true; text: qsTr("一键匹配并生成"); primary: true; enabled: !overlay.busy && selectedPhoto() !== ""; onClicked: oneClickGenerate() }
                        QGCButton { text: qsTr("导入照片"); onClicked: photoDialog.openForLoad() }
                        QGCButton { text: qsTr("导入位姿"); onClicked: poseDialog.openForLoad() }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: root._gap * 0.6
                        QGCLabel { text: qsTr("数据类型"); color: root._muted }
                        QGCComboBox {
                            Layout.fillWidth: true
                            model: [qsTr("光泵1"), qsTr("光泵2"), qsTr("光泵1-光泵2"), qsTr("AMC")]
                            currentIndex: mapGenerator.dataMode === "pump1" ? 0 :
                                          mapGenerator.dataMode === "pump2" ? 1 :
                                          mapGenerator.dataMode === "compensated" || mapGenerator.dataMode === "amc" ? 3 : 2
                            onActivated: (index) => {
                                mapGenerator.dataMode = index === 0 ? "pump1" :
                                                        index === 1 ? "pump2" :
                                                        index === 3 ? "amc" : "difference"
                            }
                        }
                    }
                    QGCButton {
                        Layout.fillWidth: true
                        text: mapGenerator.busy ? qsTr("正在生成磁图…") : qsTr("从磁测数据生成磁图并叠加")
                        enabled: !overlay.busy && !mapGenerator.busy && selectedPhoto() !== "" && selectedData() !== ""
                        onClicked: generateFromData()
                    }
                    QGCLabel {
                        Layout.fillWidth: true
                        text: qsTr("照片：%1").arg(MagLabPaths.photoDir())
                        color: root._muted; elide: Text.ElideMiddle
                        font.pointSize: ScreenTools.smallFontPointSize * 0.8
                    }
                }

                Card {
                    SectionTitle { title: qsTr("相机与投影"); hint: qsTr("按实际相机和安装角度校准。") }
                    GridLayout {
                        Layout.fillWidth: true
                        columns: 2
                        columnSpacing: root._gap
                        rowSpacing: root._gap * 0.5
                        FieldLabel { text: qsTr("水平 FOV (°)") }
                        QGCTextField {
                            Layout.fillWidth: true; text: overlay.hfov.toFixed(2)
                            inputMethodHints: Qt.ImhFormattedNumbersOnly
                            onEditingFinished: overlay.hfov = Math.max(1, Math.min(179, parseFloat(text) || 71.9))
                        }
                        FieldLabel { text: qsTr("垂直 FOV (°)") }
                        QGCTextField {
                            Layout.fillWidth: true; text: overlay.vfov.toFixed(2)
                            inputMethodHints: Qt.ImhFormattedNumbersOnly
                            onEditingFinished: overlay.vfov = Math.max(1, Math.min(179, parseFloat(text) || 49.3))
                        }
                        FieldLabel { text: qsTr("离地航高 AGL (m)") }
                        QGCTextField {
                            Layout.fillWidth: true; text: overlay.heightAGL.toFixed(2)
                            inputMethodHints: Qt.ImhFormattedNumbersOnly
                            onEditingFinished: {
                                aglUserEdited = true
                                overlay.heightAGL = Math.max(0.1, parseFloat(text) || 15)
                            }
                        }
                        QGCButton {
                            Layout.columnSpan: 2
                            Layout.fillWidth: true
                            text: qsTr("从照片高程读取 AGL")
                            enabled: selectedPhoto() !== ""
                            onClicked: {
                                aglUserEdited = false
                                applyPhotoAgl()
                            }
                        }
                        QGCButton {
                            Layout.columnSpan: 2
                            Layout.fillWidth: true
                            text: qsTr("从航磁数据读取 AGL")
                            enabled: selectedData() !== ""
                            onClicked: {
                                const value = overlay.readSurveyAgl(selectedData())
                                if (isFinite(value) && value > 0) {
                                    overlay.heightAGL = value
                                    captureStatus = qsTr("已从航磁数据读取 AGL：%1 m").arg(value.toFixed(2))
                                } else {
                                    captureStatus = qsTr("航磁数据中未找到 AGL 字段，请手动输入")
                                }
                            }
                        }
                        FieldLabel { text: qsTr("相机偏航修正 (°)") }
                        QGCTextField {
                            Layout.fillWidth: true; text: overlay.yawOffset.toFixed(2)
                            inputMethodHints: Qt.ImhFormattedNumbersOnly
                            onEditingFinished: overlay.yawOffset = parseFloat(text) || 0
                        }
                        FieldLabel { text: qsTr("磁图透明度") }
                        Slider {
                            Layout.fillWidth: true; from: 0.1; to: 0.9; stepSize: 0.05
                            value: overlay.transparency
                            onValueChanged: overlay.transparency = value
                        }
                        FieldLabel { text: qsTr("B 最小值 (nT)") }
                        QGCTextField {
                            Layout.fillWidth: true
                            placeholderText: qsTr("自动读取磁图")
                            text: manualMinValue
                            inputMethodHints: Qt.ImhFormattedNumbersOnly
                            onEditingFinished: manualMinValue = text
                        }
                        FieldLabel { text: qsTr("B 最大值 (nT)") }
                        QGCTextField {
                            Layout.fillWidth: true
                            placeholderText: qsTr("自动读取磁图")
                            text: manualMaxValue
                            inputMethodHints: Qt.ImhFormattedNumbersOnly
                            onEditingFinished: manualMaxValue = text
                        }
                    }
                }
            }

            Card {
                fillContent: true
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: root._narrow ? 360 : 600
                Layout.preferredHeight: root._narrow ? 0 : Math.max(600, root.height - 155)
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: root._gap

                    RowLayout {
                        Layout.fillWidth: true
                        QGCButton { text: qsTr("叠加结果"); primary: previewMode === 0; onClicked: previewMode = 0 }
                        QGCButton { text: qsTr("磁图"); primary: previewMode === 1; onClicked: previewMode = 1 }
                        Item { Layout.fillWidth: true }

                        QGCButton {
                            text: qsTr("复原")
                            onClicked: previewView.resetView()
                            ToolTip.visible: hovered && !ScreenTools.isMobile
                            ToolTip.text: qsTr("恢复完整照片显示")
                        }
                        Slider {
                            Layout.preferredWidth: 150
                            from: previewView.fitZoom
                            to: previewView.fitZoom * previewView.maxZoomFactor
                            value: previewView.zoom
                            onMoved: previewView.zoom = value
                        }
                        QGCLabel {
                            text: Math.round(previewView.zoom / Math.max(0.0001, previewView.fitZoom) * 100) + "%"
                            color: root._muted
                            font.family: "Times New Roman"
                            font.bold: true
                        }
                        Button {
                            id: resetPreviewButton
                            visible: false
                            width: 40
                            height: 40
                            padding: 0
                            scale: hovered ? 1.06 : 1.0
                            hoverEnabled: !ScreenTools.isMobile
                            onClicked: previewView.resetView()
                            ToolTip.visible: hovered && !ScreenTools.isMobile
                            ToolTip.text: qsTr("重置缩放")
                            ToolTip.delay: 500

                            background: Item {
                                Rectangle {
                                    anchors.fill: parent
                                    radius: width / 2
                                    gradient: Gradient {
                                        GradientStop { position: 0.0; color: "#FFFFFF" }
                                        GradientStop { position: 0.45; color: "#EAF5F7" }
                                        GradientStop { position: 1.0; color: "#B7D5DB" }
                                    }
                                    border.width: 1
                                    border.color: "#9FC3CA"
                                }
                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.top: parent.top
                                    anchors.leftMargin: parent.width * 0.20
                                    anchors.topMargin: parent.height * 0.14
                                    width: parent.width * 0.34
                                    height: parent.height * 0.26
                                    radius: width / 2
                                    color: "#FFFFFF"
                                    opacity: 0.78
                                }
                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    anchors.margins: 3
                                    height: parent.height * 0.25
                                    radius: width / 2
                                    color: "#4C8C98"
                                    opacity: 0.10
                                }
                            }
                            contentItem: QGCColoredImage {
                                source: "/InstrumentValueIcons/reload.svg"
                                color: "#31506B"
                                fillMode: Image.PreserveAspectFit
                                width: 20
                                height: 20
                                anchors.centerIn: parent
                            }
                        }
                        QGCButton {
                            text: qsTr("保存叠加图")
                            primary: true
                            enabled: overlay.hasPreview && !overlay.busy
                            onClicked: {
                                // Save the actual rendered preview so axes,
                                // labels, colour bar, legend and route match
                                // the screen exactly (including current zoom).
                                if (!overlay.hasPreview) return
                                previewView.captureFrame = true
                                previewView.grabToImage(function(result) {
                                    previewView.captureFrame = false
                                    const path = overlay.savePreviewImage(result.image)
                                    if (path.length > 0) captureStatus = qsTr("已保存 300 DPI 叠加图：%1").arg(path)
                                })
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: root._gap * 0.8
                        QGCLabel { text: qsTr("显示图层"); color: root._muted }
                        QGCCheckBox {
                            text: qsTr("照片")
                            checked: overlay.showPhoto
                            onClicked: overlay.showPhoto = checked
                        }
                        QGCCheckBox {
                            text: qsTr("磁图")
                            checked: overlay.showMap
                            onClicked: overlay.showMap = checked
                        }
                        QGCCheckBox {
                            text: qsTr("轨迹")
                            checked: overlay.showTrajectory
                            onClicked: overlay.showTrajectory = checked
                        }
                        QGCLabel { text: qsTr("去均值"); color: root._muted }
                        Switch {
                            checked: mapGenerator.removeMean
                            onToggled: {
                                mapGenerator.removeMean = checked
                                if (root.mapSourceMode === 1 &&
                                        selectedPhoto() !== "" && selectedData() !== "" &&
                                        !mapGenerator.busy) {
                                    root.generateFromData()
                                }
                            }
                        }
                        Item { Layout.fillWidth: true }
                    }

                    ZoomablePreview {
                        id: previewView
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.minimumHeight: 360
                        source: previewMode === 0
                                ? (overlay.previewPath.length > 0 ? ("file://" + overlay.previewPath) : "")
                                : (selectedMap() !== "" ? ("file://" + selectedMap()) : "")
                        originalSize: previewMode === 0
                                      ? Qt.size(overlay.outputWidth, overlay.outputHeight)
                                      : Qt.size(0, 0)
                        emptyText: previewMode === 0 ? qsTr("生成预览后在此显示") : qsTr("选择磁图后在此预览")
                        coordinateText: previewMode === 0 ? overlayCoordinateText : mapCoordinateText
                        coordinateActionText: root.planningEnabled && root.selectedCoordinate.isValid ? qsTr("规划扫测") : ""
                        planningEnabled: root.planningEnabled
                        planningActive: root.planningActive
                        onPlanningToggled: (enabled) => {
                            root.planningActive = enabled
                            if (enabled && root.selectedCoordinate.isValid) {
                                root.planningPlanCreated = true
                                root.requestSurveyPlan()
                            } else if (!enabled) {
                                root.planningPlanCreated = false
                            }
                        }
                        secondaryCoordinateActionText: qsTr("圈选范围")
                        surveyGeoPolygon: root.surveyGeoPolygon
                        surveyImagePolygon: root.surveyImagePolygon
                        surveyImageRouteLines: root.surveyImageRouteLines
                        onCoordinateActionClicked: requestSurveyPlan()
                        rangeSelectionEnabled: root.rangeSelectionEnabled
                        onRangeSelectionToggled: (enabled) => {
                            if (enabled && root.planningEnabled) {
                                root.rangeSelectionEnabled = true
                                previewView.regionSelectionActive = true
                                captureStatus = qsTr("在预览图上拖动圈选范围")
                            } else {
                                root.rangeSelectionEnabled = false
                                previewView.regionSelectionActive = false
                            }
                        }
                        onSelectionCommitted: (points, width, height) => {
                            // Keep the range-selection toggle on so the user can
                            // continue moving/resizing/rotating the same box.
                            selectSurveyPolygon(points, width, height)
                        }
                        showGeo: previewMode === 0 ? overlay.hasPreview : selectedMap() !== ""
                        colorBands: MagSurveySettings.magMapLevels
                        geoMinLon: previewMode === 0 ? overlay.geoMinLon : (mapGeo.minLon || 0)
                        geoMaxLon: previewMode === 0 ? overlay.geoMaxLon : (mapGeo.maxLon || 0)
                        geoMinLat: previewMode === 0 ? overlay.geoMinLat : (mapGeo.minLat || 0)
                        geoMaxLat: previewMode === 0 ? overlay.geoMaxLat : (mapGeo.maxLat || 0)
                        mapMinValue: previewMode === 0 ? overlay.mapMinValue : (mapGeo.hasRange ? mapGeo.minValue : 0)
                        mapMaxValue: previewMode === 0 ? overlay.mapMaxValue : (mapGeo.hasRange ? mapGeo.maxValue : 0)
                        metersPerPixel: previewMode === 0
                                        ? (mapGeo.metersPerPixel || overlay.metersPerPixel)
                                        : (mapGeo.metersPerPixel || 0)
                        trajectoryPoints: previewMode === 0 && overlay.showTrajectory
                                         ? overlay.trajectoryPoints : []
                        onImageClicked: (x, y, width, height) => {
                            if (previewMode === 0) updateOverlayCoordinate(x, y, width, height)
                            else updateMapCoordinate(x, y, width, height)
                        }
                    }

                    QGCLabel {
                        Layout.fillWidth: true
                        text: previewMode === 0
                              ? (overlay.outputPath.length > 0 ? overlay.outputPath
                                 : (overlay.previewPath.length > 0 ? qsTr("预览未保存") : qsTr("尚未生成预览")))
                              : (selectedMap().length > 0 ? selectedMap() : qsTr("尚未选择磁图"))
                        color: root._muted; elide: Text.ElideMiddle
                        font.pointSize: ScreenTools.smallFontPointSize * 0.82
                    }
                    QGCLabel {
                        Layout.fillWidth: true
                        visible: overlay.errorString.length > 0
                        text: overlay.errorString; color: "#C53030"; wrapMode: Text.WordWrap
                        font.pointSize: ScreenTools.smallFontPointSize
                    }
                }
            }
        }
    }

    QGCFileDialog {
        id: photoDialog
        title: qsTr("导入照片")
        folder: MagLabPaths.photoDir()
        nameFilters: [qsTr("图片 (*.jpg *.jpeg *.png)"), qsTr("所有文件 (*)")]
        onAcceptedForLoad: (file) => {
            importedPhoto = file
            applyPhotoAgl()
            captureStatus = qsTr("已导入照片：%1").arg(file)
            close()
        }
    }
    QGCFileDialog {
        id: poseDialog
        title: qsTr("导入位姿文件")
        folder: MagLabPaths.photoDir()
        nameFilters: [qsTr("位姿文件 (*.txt)"), qsTr("所有文件 (*)")]
        onAcceptedForLoad: (file) => {
            if (selectedPhoto() !== "" && overlay.importPoseSidecar(selectedPhoto(), file)) captureStatus = qsTr("已导入位姿文件")
            else captureStatus = qsTr("位姿导入失败：请先选择照片")
            close()
        }
    }
    QGCFileDialog {
        id: bundleDialog
        title: qsTr("导入任务包")
        folder: MagLabPaths.rootDir()
        nameFilters: [qsTr("Maglab 任务包 (*.json)"), qsTr("所有文件 (*)")]
        onAcceptedForLoad: (file) => { importBundle(file); close() }
    }
}
