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
    color: "#FFFFFF"

    QGCPalette { id: qgcPal; colorGroupEnabled: true }

    readonly property var sensor: SimpleTest
    readonly property var videoManager: QGroundControl.videoManager
    readonly property string sessionName: MissionArchiveManager.currentSessionName
    readonly property color _ink: "#102A43"
    readonly property color _muted: "#536D82"
    readonly property color _line: "#DDE7EF"
    readonly property color _teal: "#087B7B"
    readonly property color _soft: "#F1F5F9"
    readonly property real _gap: 12
    readonly property real _pad: 14
    readonly property real _radius: 11
    readonly property bool _narrow: width < 960
    property bool showPreview: false
    property bool twinMode: false
    property string renderedPhoto: ""
    property string renderedData: ""
    property string renderedMap: ""
    function selectTwinCapture(path, data) {
        if (!path && !data) return
        if ((path || "") === selectedPhoto() && (data || "") === selectedData()) return
        clearDetections()
        refreshLists()
        importedPhoto = ""
        importedMap = ""
        importedData = ""
        photoIndex = photoModel.indexOf(path)
        dataIndex = dataModel.findIndex(row => row.path === data)
        if (path && photoIndex < 0) importedPhoto = path
        if (data && dataIndex < 0) importedData = data
        if (path && path === MagTwinSession.evidence.photo && MagTwinSession.evidence.agl > 0) {
            aglUserEdited = true
            overlay.heightAGL = MagTwinSession.evidence.agl
        } else if (path) {
            aglUserEdited = true
            captureStatus = qsTr("请核对离地航高后再生成叠加图")
        }
        if (path && !overlay.hasPhotoSidecar(path)) captureStatus = qsTr("请先导入这张照片的位姿")
        const corrected = MagTwinSession.evidence.corrected
        if (corrected && data === corrected)
            mapGenerator.dataMode = MagTwinSession.evidence.algorithm === "AMC" ? "amc" : "itlacnn"
    }
    function syncTwin() {
        if (!overlay.hasPreview || renderedPhoto !== selectedPhoto() || renderedData !== selectedData()
                || renderedMap !== selectedMap()) {
            captureStatus = qsTr("请先用当前照片和数据生成叠加图")
            return
        }
        const path = overlay.saveTwinOverlay()
        if (!path) return
        MagTwinSession.publish("overlay", {photo: renderedPhoto, data: renderedData, photoData: renderedData,
            map: renderedMap, overlay: path, channel: mapGenerator.dataMode,
            corners: [[overlay.geoMinLon, overlay.geoMaxLat], [overlay.geoMaxLon, overlay.geoMaxLat],
                      [overlay.geoMaxLon, overlay.geoMinLat], [overlay.geoMinLon, overlay.geoMinLat]]})
        captureStatus = MagTwinSession.errorString || (MagTwinSession.evidence.image
                        ? qsTr("已同步至 3D 图层") : qsTr("已保存图片，3D 预览加载失败"))
    }

    property var photoModel: []
    property var photoDisplayModel: []
    property var dataModel: []
    property int photoIndex: -1
    property int dataIndex: -1
    property string importedPhoto: ""
    property string importedMap: ""
    property string importedData: ""
    property string importedBundle: ""
    property string captureStatus: ""
    readonly property bool capturePending: !!snapshot.pending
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
    property string manualMinValue: MagSurveySettings.photoMagMin
    property string manualMaxValue: MagSurveySettings.photoMagMax
    property var yoloRows: []
    property var yoloOverlayBoxes: []
    property bool showYoloLayer: true

    PhotoOverlayController { id: overlay }
    Handle { id: mapGenerator }
    YoloDetectionController { id: yoloDetector }

    function syncPhotoCalibration() {
        overlay.hfov = MagSurveySettings.photoHfov
        overlay.vfov = MagSurveySettings.photoVfov
    }

    function refreshYoloRows() {
        const source = selectedData()
        const detections = yoloDetector.detections || []
        if (source === "" || yoloDetector.dataPath !== source) {
            yoloRows = []
            yoloOverlayBoxes = []
            return
        }
        const rows = []
        const boxes = []
        const photo = selectedPhoto()
        const toPreviewPixel = function(lon, lat) {
            if (!isFinite(lon) || !isFinite(lat) || photo === "" || !overlay.hasPreview ||
                    renderedPhoto !== photo || renderedData !== source) return null
            const pixel = overlay.geoToPixel(photo, lon, lat)
            return pixel.valid ? { x: pixel.x, y: pixel.y } : null
        }
        for (let i = 0; i < detections.length; ++i) {
            const d = detections[i]
            const lon1 = Number(d.lon1)
            const lat1 = Number(d.lat1)
            const lon2 = Number(d.lon2)
            const lat2 = Number(d.lat2)
            if (d.centerLon == null || d.centerLat == null) continue
            const centerLon = Number(d.centerLon)
            const centerLat = Number(d.centerLat)
            if (!Number.isFinite(centerLon) || !Number.isFinite(centerLat)
                    || Math.abs(centerLon) > 180 || Math.abs(centerLat) > 90) continue
            const firstPixel = toPreviewPixel(lon1, lat1)
            const secondPixel = toPreviewPixel(lon2, lat1)
            const thirdPixel = toPreviewPixel(lon2, lat2)
            const fourthPixel = toPreviewPixel(lon1, lat2)
            rows.push({
                index: d.index,
                label: "#" + String(d.index).padStart(2, "0"),
                confidence: d.confidence,
                centerLon: centerLon,
                centerLat: centerLat,
                firstLon: lon1,
                firstLat: lat1,
                secondLon: lon2,
                secondLat: lat2
            })
            if (firstPixel && secondPixel && thirdPixel && fourthPixel) {
                boxes.push({
                    label: rows[rows.length - 1].label,
                    points: [firstPixel, secondPixel, thirdPixel, fourthPixel]
                })
            }
        }
        yoloRows = rows
        yoloOverlayBoxes = boxes
    }
    function syncYolo() {
        if (twinMode && yoloReady && yoloSyncPending && yoloDetector.dataPath === selectedData()) {
            yoloSyncPending = false
            MagTwinSession.publish("detection", {data: selectedData(), detections: yoloRows})
            captureStatus = qsTr("已同步 %1 个候选点至 3D").arg(yoloRows.length)
        }
    }
    property bool yoloReady: false
    property bool yoloSyncPending: false
    function runYolo() {
        yoloReady = false
        confidenceInput.commit()
        iouInput.commit()
        if (selectedData() === "") {
            captureStatus = qsTr("请先选择磁测数据")
            return
        }
        yoloDetector.runForData(selectedData())
    }

    Component.onCompleted: {
        syncPhotoCalibration()
        if (yoloDetector.modelPath === "") yoloDetector.modelPath = yoloDetector.suggestedModelPath()
        refreshLists()
    }
    // Only explicit source changes invalidate detections, not an index shift after a rescan.
    function clearDetections() {
        yoloReady = false
        yoloDetector.clear()
        yoloRows = []
        yoloOverlayBoxes = []
    }
    function resetPlanningSelection() {
        planningActive = false
        planningPlanCreated = false
        rangeSelectionEnabled = false
        selectedCoordinate = QtPositioning.coordinate()
        mapCoordinateText = ""
        overlayCoordinateText = ""
        updateSurveyPreview()
    }
    onPreviewModeChanged: resetPlanningSelection()
    onImportedMapChanged: if (previewMode === 1) resetPlanningSelection()

    Connections {
        target: MagLabPaths
        function onFileRestored(path) { root.refreshLists() }
        function onFileTrashed(path) {
            if (root.selectedData() === path || root.selectedPhoto() === path) root.clearDetections()
            if (root.selectedData() === path) { root.dataIndex = -1; root.importedData = "" }
            if (root.selectedPhoto() === path) { root.photoIndex = -1; root.importedPhoto = "" }
            if (root.renderedData === path) root.renderedData = ""
            if (root.importedMap === path) root.importedMap = ""
            root.refreshLists()
        }
        function onSurveyFileRenamed(oldPath, newPath) {
            if (root.selectedData() === oldPath) root.importedData = newPath
            if (root.renderedData === oldPath) root.renderedData = newPath
            root.refreshLists()
        }
    }

    function refreshLists() {
        filesQuery.refresh("photos", -1)
    }
    MagLabFileQuery {
        id: filesQuery
        onReady: result => {
            // Read the selection at completion so an intervening camera capture or
            // manual choice wins over the snapshot taken when the scan was queued.
            const photo = root.selectedPhoto()
            const data = root.selectedData()
            root.photoDisplayModel = result.images
            root.photoModel = result.images.map(f => f.path)
            root.dataModel = result.surveys
            root.photoIndex = photo ? root.photoModel.indexOf(photo) : (root.photoModel.length ? 0 : -1)
            root.dataIndex = root.dataModel.findIndex(f => data ? f.path === data : f.mode === MagSurveySettings.mode)
            root.importedPhoto = root.photoIndex < 0 ? photo : ""
            root.importedData = root.dataIndex < 0 ? data : ""
            if (!photo && root.photoIndex >= 0 && !overlay.hasPreview) root.applyPhotoAgl()
        }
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
        clearDetections()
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

    MagLabCapture {
        id: snapshot
        twinMode: root.twinMode
        onNotify: text => root.captureStatus = text
        onSaved: (path, located, agl) => {
            root.clearDetections()
            root.importedPhoto = path
            root.photoIndex = -1
            root.refreshLists()
            root.importedMap = ""
            if (!located) {
                root.importedPhoto = path
                root.captureStatus = qsTr("照片已保存，请导入位姿后再叠加")
                return
            }
            root.aglUserEdited = true
            if (agl > 0) overlay.heightAGL = agl
            else root.captureStatus = qsTr("照片已保存，请核对离地航高")
        }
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
            updateSurveyPreview()
            selectedCoordinate = QtPositioning.coordinate(geo.lat, geo.lon)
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
            const geo = previewMode === 1
                    ? overlay.mapPixelToGeo(selectedMap(), points[i].x, points[i].y)
                    : overlay.pixelToGeo(selectedPhoto(), points[i].x, points[i].y)
            if (!geo.valid || !QtPositioning.coordinate(geo.lat, geo.lon).isValid) {
                selectedCoordinate = QtPositioning.coordinate()
                updateSurveyPreview()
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
        surveyWidth = Math.max(1, geoPoints[0].distanceTo(geoPoints[1]))
        surveyHeight = Math.max(1, geoPoints[1].distanceTo(geoPoints[2]))
        // A committed polygon issues exactly one planning request. Do not
        // also dispatch the live point-following handler for this center.
        committingPolygon = true
        selectedCoordinate = QtPositioning.coordinate(latSum / geoPoints.length, lonSum / geoPoints.length)
        committingPolygon = false
        root.planningPlanCreated = true
        requestSurveyPlan()
    }

    property bool committingPolygon: false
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
        if (!root.committingPolygon && root.planningEnabled && root.planningActive &&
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
        target: overlay
        function onBusyChanged() {
            if (overlay.busy) {
                root.renderedPhoto = root.selectedPhoto()
                root.renderedData = root.selectedData()
                root.renderedMap = root.selectedMap()
            }
        }
        function onFinished(success) {
            if (success) refreshYoloRows()
        }
    }
    Connections {
        target: mapGenerator
        function onGenerationFinished() {
            if (mapGenerator.magmapFilePath === "") return
            if (mapGenerator.magmapPath !== root.selectedData()) {
                root.captureStatus = qsTr("磁测文件已切换，请重新生成")
                return
            }
            importedMap = mapGenerator.magmapFilePath
            mapSourceMode = 1
            captureStatus = qsTr("磁图已生成，正在叠加…")
            const minSetting = parseFloat(MagSurveySettings.photoMagMin)
            const maxSetting = parseFloat(MagSurveySettings.photoMagMax)
            const hasRange = isFinite(minSetting) && isFinite(maxSetting) && maxSetting > minSetting
            overlay.generate(selectedPhoto(), mapGenerator.magmapFilePath,
                             hasRange ? minSetting : mapGenerator.mapMinValue,
                             hasRange ? maxSetting : mapGenerator.mapMaxValue,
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
    Connections {
        target: MagSurveySettings
        function onPhotoOverlaySettingsChanged() {
            root.syncPhotoCalibration()
            root.refreshYoloRows()
        }
    }

    Connections {
        target: yoloDetector
        function onDetectionsChanged() {
            root.refreshYoloRows()
            root.yoloSyncPending = true
        }
        function onFinished(success) {
            root.yoloReady = success
            root.yoloSyncPending = success
            root.syncYolo()
        }
        function onErrorStringChanged() {
            if (yoloDetector.errorString.length > 0) captureStatus = yoloDetector.errorString
        }
    }

    component SectionTitle: MagUi.SectionLabel {}
    component FieldLabel: MagUi.FieldLabel {}

    ColumnLayout {
        anchors.fill: parent
        spacing: root._gap
        GridLayout {
            Layout.fillWidth: true
            columns: root.width < 760 ? 1 : 2
            rowSpacing: 4
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Rectangle {
                    implicitWidth: 8; implicitHeight: 8; radius: 4
                    color: videoManager.decoding ? "#1E9E6A" : "#B7791F"
                }
                MagUi.Action {
                    text: capturePending ? qsTr("拍摄中…") : qsTr("拍摄照片")
                    primary: true
                    enabled: videoManager.decoding && !overlay.busy && !capturePending
                    onClicked: snapshot.capture()
                }
                MagUi.Action { text: qsTr("导入任务包"); onClicked: bundleDialog.openForLoad() }
                MagUi.Action { text: qsTr("刷新"); onClicked: refreshLists() }
                Item { Layout.fillWidth: true }
            }
            RowLayout {
                spacing: 5
                FieldLabel { text: qsTr("航点规划"); color: root._muted }
                MagUi.Toggle {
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
                MagUi.Check {
                    text: qsTr("上传后保留范围")
                    checked: root.keepPlanOverlay
                    onClicked: root.keepPlanOverlay = checked
                }
            }
        }
        QGCLabel {
            visible: root.captureStatus.length > 0
            Layout.fillWidth: true
            text: root.captureStatus
            wrapMode: Text.WrapAnywhere
            color: root._muted
            font.pixelSize: 13
            ToolTip.visible: statusHover.hovered
            ToolTip.text: text
            HoverHandler { id: statusHover }
        }
        RowLayout {
            visible: root._narrow
            MagUi.Action { text: qsTr("参数"); primary: !root.showPreview; onClicked: root.showPreview = false }
            MagUi.Action { text: qsTr("预览"); primary: root.showPreview; onClicked: root.showPreview = true }
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: root._gap
            Flickable {
                visible: !root._narrow || !root.showPreview
                Layout.fillWidth: root._narrow
                Layout.preferredWidth: root._narrow ? -1 : Math.min(410, root.width * 0.37)
                Layout.fillHeight: true
                contentHeight: controls.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar {}
                ColumnLayout {
                    id: controls
                    width: parent.width - 8
                    spacing: root._gap
                    Card {
                        SectionTitle { text: qsTr("数据来源") }
                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            columnSpacing: root._gap
                            rowSpacing: root._gap * 0.45
                            FieldLabel { text: qsTr("照片") }
                            MagFilePicker {
                                Layout.fillWidth: true
                                title: qsTr("选择照片")
                                images: true
                                model: root.photoDisplayModel
                                externalPath: root.importedPhoto
                                onRefreshRequested: root.refreshLists()
                                currentIndex: photoIndex
                                onActivated: (index) => {
                                    if (selectedPhoto() !== photoModel[index]) root.clearDetections()
                                    importedPhoto = ""
                                    photoIndex = index
                                    if (!overlay.hasPhotoSidecar(selectedPhoto())) captureStatus = qsTr("缺少位姿，请导入位姿")
                                    else applyPhotoAgl()
                                }
                            }
                            FieldLabel { text: qsTr("磁测数据") }
                            MagFilePicker {
                                Layout.fillWidth: true
                                model: root.dataModel
                                externalPath: root.importedData
                                onRefreshRequested: root.refreshLists()
                                currentIndex: dataIndex
                                onActivated: (index) => {
                                    importedData = ""
                                    dataIndex = index
                                    root.mapSourceMode = 1
                                    root.importedMap = ""
                                    root.clearDetections()
                                }
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: root._gap
                            MagUi.Action { Layout.fillWidth: true; text: qsTr("匹配生成"); primary: true; enabled: !overlay.busy && selectedPhoto() !== ""; onClicked: oneClickGenerate() }
                            MagUi.Action { text: qsTr("导入照片"); onClicked: photoDialog.openForLoad() }
                            MagUi.Action { text: qsTr("导入位姿"); onClicked: poseDialog.openForLoad() }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: root._gap * 0.6
                            FieldLabel { text: qsTr("数据类型"); color: root._muted }
                            MagUi.Choice {
                                Layout.fillWidth: true
                                model: [qsTr("1 号总场"), qsTr("2 号总场"), qsTr("总场差 (1−2)"), qsTr("AMC"), qsTr("ITL-ACNN")]
                                currentIndex: mapGenerator.dataMode === "pump1" ? 0 :
                                              mapGenerator.dataMode === "pump2" ? 1 :
                                              mapGenerator.dataMode === "compensated" || mapGenerator.dataMode === "amc" ? 3 :
                                              mapGenerator.dataMode === "itlacnn" ? 4 : 2
                                onActivated: (index) => {
                                    mapGenerator.dataMode = index === 0 ? "pump1" :
                                                            index === 1 ? "pump2" :
                                                            index === 3 ? "amc" :
                                                            index === 4 ? "itlacnn" : "difference"
                                }
                            }
                        }
                        MagUi.Action {
                            Layout.fillWidth: true
                            text: mapGenerator.busy ? qsTr("正在生成磁图…") : qsTr("生成磁图并叠加")
                            enabled: !overlay.busy && !mapGenerator.busy && selectedPhoto() !== "" && selectedData() !== ""
                            onClicked: generateFromData()
                        }
                    }

                    Card {
                        SectionTitle { text: qsTr("相机与投影") }
                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            columnSpacing: root._gap
                            rowSpacing: root._gap * 0.5
                            FieldLabel { text: qsTr("离地航高 AGL (m)") }
                            MagUi.Field {
                                Layout.fillWidth: true; text: overlay.heightAGL.toFixed(2)
                                inputMethodHints: Qt.ImhFormattedNumbersOnly
                                onEditingFinished: {
                                    aglUserEdited = true
                                    overlay.heightAGL = Math.max(0.1, parseFloat(text) || 15)
                                }
                            }
                            MagUi.Action {
                                Layout.fillWidth: true
                                text: qsTr("照片读取 AGL")
                                enabled: selectedPhoto() !== ""
                                onClicked: {
                                    aglUserEdited = false
                                    applyPhotoAgl()
                                }
                            }
                            MagUi.Action {
                                Layout.fillWidth: true
                                text: qsTr("航磁读取 AGL")
                                enabled: selectedData() !== ""
                                onClicked: {
                                    const value = overlay.readSurveyAgl(selectedData())
                                    if (isFinite(value) && value > 0) {
                                        overlay.heightAGL = value
                                        captureStatus = qsTr("已航磁读取 AGL：%1 m").arg(value.toFixed(2))
                                    } else {
                                        captureStatus = qsTr("航磁数据中未找到 AGL 字段，请手动输入")
                                    }
                                }
                            }
                            FieldLabel { text: qsTr("相机偏航修正 (°)") }
                            MagUi.Field {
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
                        }
                    }

                    Card {
                        SectionTitle { text: qsTr("YOLO 目标检测") }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: root._gap * 0.6
                            FieldLabel { text: qsTr("置信度"); color: root._muted }
                            MagUi.Field {
                                id: confidenceInput
                                Layout.preferredWidth: 62
                                text: "0.50"
                                inputMethodHints: Qt.ImhFormattedNumbersOnly
                                validator: DoubleValidator { bottom: 0.01; top: 0.99; decimals: 2; locale: "C"; notation: DoubleValidator.StandardNotation }
                                function commit() {
                                    if (acceptableInput) yoloDetector.confidence = Number(text)
                                    text = yoloDetector.confidence.toFixed(2)
                                }
                                onTextEdited: if (acceptableInput) yoloDetector.confidence = Number(text)
                                onActiveFocusChanged: if (!activeFocus) { commit(); root.syncYolo() }
                                onAccepted: { commit(); root.syncYolo() }
                            }
                            FieldLabel { text: qsTr("IoU"); color: root._muted }
                            MagUi.Field {
                                id: iouInput
                                Layout.preferredWidth: 62
                                enabled: !yoloDetector.busy
                                text: "0.20"
                                inputMethodHints: Qt.ImhFormattedNumbersOnly
                                validator: DoubleValidator { bottom: 0.01; top: 0.99; decimals: 2; locale: "C"; notation: DoubleValidator.StandardNotation }
                                function commit() {
                                    if (acceptableInput && Number(text) !== yoloDetector.iouThreshold) {
                                        root.yoloReady = false
                                        yoloDetector.iouThreshold = Number(text)
                                    }
                                    text = yoloDetector.iouThreshold.toFixed(2)
                                }
                                onActiveFocusChanged: if (!activeFocus) commit()
                                onAccepted: commit()
                            }
                            MagUi.Action {
                                Layout.fillWidth: true
                                text: yoloDetector.busy ? qsTr("检测中…") : qsTr("检测")
                                primary: true
                                enabled: !yoloDetector.busy && yoloDetector.libtorchAvailable &&
                                         root.selectedData() !== "" && yoloDetector.modelPath !== ""
                                onClicked: root.runYolo()
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            MagUi.Check {
                                Layout.fillWidth: true
                                text: qsTr("显示检测框")
                                checked: root.showYoloLayer
                                onClicked: root.showYoloLayer = checked
                            }
                            MagUi.Choice {
                                Layout.preferredWidth: 126
                                model: [qsTr("全部"), qsTr("最高 1 框"), qsTr("最高 2 框")]
                                currentIndex: yoloDetector.displayLimit
                                onActivated: index => {
                                    yoloDetector.displayLimit = index
                                    root.syncYolo()
                                }
                            }
                        }
                        FieldLabel {
                            Layout.fillWidth: true
                            visible: yoloDetector.errorString.length > 0
                            text: yoloDetector.errorString
                            color: "#C53030"
                            wrapMode: Text.WordWrap
                        }
                        FieldLabel {
                            Layout.fillWidth: true
                            visible: !yoloDetector.libtorchAvailable
                            text: qsTr("当前构建未启用 LibTorch，无法运行 YOLO。")
                            color: "#C53030"
                            wrapMode: Text.WordWrap
                        }
                        Repeater {
                            model: root.yoloRows
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                RowLayout {
                                    Layout.fillWidth: true
                                    FieldLabel {
                                        text: modelData.label
                                        color: root._ink
                                        font.bold: true
                                    }
                                    FieldLabel {
                                        Layout.fillWidth: true
                                        text: Number(modelData.centerLon).toFixed(6) + ", " + Number(modelData.centerLat).toFixed(6)
                                        color: root._muted
                                        elide: Text.ElideRight
                                    }
                                    FieldLabel {
                                        text: (100 * Number(modelData.confidence)).toFixed(1) + "%"
                                        color: root._teal
                                        font.bold: true
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Card {
                visible: !root._narrow || root.showPreview
                fillContent: true
                Layout.fillWidth: true
                Layout.fillHeight: true
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: root._gap

                    RowLayout {
                        Layout.fillWidth: true
                        MagUi.Action { text: qsTr("叠加结果"); primary: previewMode === 0; onClicked: previewMode = 0 }
                        MagUi.Action { text: qsTr("磁图"); primary: previewMode === 1; onClicked: previewMode = 1 }
                        Item { Layout.fillWidth: true }

                        MagUi.Action {
                            text: qsTr("复原")
                            onClicked: previewView.resetView()
                            ToolTip.visible: hovered && !ScreenTools.isMobile
                            ToolTip.text: qsTr("恢复完整照片显示")
                        }
                        Slider {
                            Layout.preferredWidth: 120
                            visible: previewView.width > 570
                            from: previewView.minZoom
                            to: previewView.fitZoom * previewView.maxZoomFactor
                            value: previewView.zoom
                            onMoved: previewView.zoom = value
                        }
                        FieldLabel {
                            visible: previewView.width > 570
                            text: Math.round(previewView.zoom / Math.max(0.0001, previewView.fitZoom) * 100) + "%"
                            color: root._muted
                            font.family: ScreenTools.normalFontFamily
                            font.bold: true
                        }
                        MagUi.Action {
                            text: previewView.width < 440 ? qsTr("保存") : qsTr("保存叠加图")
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
                        MagUi.Action {
                            visible: root.twinMode
                            text: qsTr("同步至 3D")
                            enabled: overlay.hasPreview && !overlay.busy && !mapGenerator.busy
                            primary: true
                            onClicked: root.syncTwin()
                        }
                        FieldLabel { visible: !root.twinMode && previewView.width > 500; text: qsTr("显示图层"); color: root._muted }
                        MagUi.Check {
                            text: qsTr("照片")
                            checked: overlay.showPhoto
                            onClicked: overlay.showPhoto = checked
                        }
                        MagUi.Check {
                            text: qsTr("磁图")
                            checked: overlay.showMap
                            onClicked: overlay.showMap = checked
                        }
                        MagUi.Check {
                            text: qsTr("轨迹")
                            checked: overlay.showTrajectory
                            onClicked: overlay.showTrajectory = checked
                        }
                        FieldLabel { text: qsTr("去均值"); color: root._muted }
                        MagUi.Toggle {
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
                        Layout.minimumHeight: 90
                        source: previewMode === 0
                                ? (overlay.previewPath.length > 0 ? ("file://" + overlay.previewPath) : "")
                                : (selectedMap() !== "" ? ("file://" + selectedMap()) : "")
                        sourceDimensions: previewMode === 0
                                      ? Qt.size(overlay.outputWidth, overlay.outputHeight)
                                      : Qt.size(0, 0)
                        emptyText: previewMode === 0 ? qsTr("暂无预览") : qsTr("暂无磁图")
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
                        detectionBoxes: previewMode === 0 ? root.yoloOverlayBoxes : []
                        showDetectionBoxes: root.showYoloLayer
                        onImageClicked: (x, y, width, height) => {
                            if (previewMode === 0) updateOverlayCoordinate(x, y, width, height)
                            else updateMapCoordinate(x, y, width, height)
                        }
                    }

                    FieldLabel {
                        Layout.fillWidth: true
                        visible: previewMode === 0 ? overlay.previewPath.length > 0 : selectedMap().length > 0
                        text: previewMode === 0
                              ? (overlay.outputPath.length > 0 ? overlay.outputPath
                                 : (overlay.previewPath.length > 0 ? qsTr("预览未保存") : qsTr("尚未生成预览")))
                              : (selectedMap().length > 0 ? selectedMap() : qsTr("尚未选择磁图"))
                        color: root._muted; elide: Text.ElideMiddle
                    }
                    FieldLabel {
                        Layout.fillWidth: true
                        visible: overlay.errorString.length > 0
                        text: overlay.errorString; color: "#C53030"; wrapMode: Text.WordWrap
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
            if (selectedPhoto() !== file) root.clearDetections()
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
