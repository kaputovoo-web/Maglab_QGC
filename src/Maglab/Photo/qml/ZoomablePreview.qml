import QtQuick
import QtQuick.Controls

import QGroundControl
import QGroundControl.Controls

/// Simple zoom/pan preview for a photo overlay or magnetic map.
/// Tap coordinates are converted back to original image pixels.
Item {
    id: root

    function magColor(bandIndex, bandCount) {
        const count = bandCount || 32
        const t = (bandIndex + 0.5) / count
        const stops = [[0.051, 0.278, 0.631], [0.337, 0.706, 0.914],
                       [0.0, 0.620, 0.451], [1.0, 0.757, 0.027],
                       [0.827, 0.184, 0.184]]
        const scaled = Math.max(0, Math.min(0.999999, t)) * (stops.length - 1)
        const i = Math.min(stops.length - 2, Math.floor(scaled))
        const f = scaled - i
        return Qt.rgba(stops[i][0] + (stops[i + 1][0] - stops[i][0]) * f,
                       stops[i][1] + (stops[i + 1][1] - stops[i][1]) * f,
                       stops[i][2] + (stops[i + 1][2] - stops[i][2]) * f, 1.0)
    }
    implicitWidth:  640
    implicitHeight: 420

    property string source:      ""
    property string emptyText:   qsTr("暂无预览")
    property real   zoom:        1.0
    property real   minZoom:     0.1
    property real   maxZoom:     5.0
    property real   maxZoomFactor: 5.0
    property size   sourceDimensions: Qt.size(0, 0)
    property size decodedSize: Qt.size(0, 0)
    readonly property size originalSize: sourceDimensions.width > 1 && sourceDimensions.height > 1
                                          ? sourceDimensions : decodedSize
    property string coordinateText: ""
    property real   markerX:    -1
    property real   markerY:    -1
    property bool   autoFit:    true
    /// When true, transient UI chrome (zoom badge / coordinate bar) is hidden
    /// so grabToImage() captures only the chart, axes and legend.
    property bool   captureFrame: false
    property bool   showGeo:     false
    property int    colorBands:   32
    property double geoMinLon:   0
    property double geoMaxLon:   0
    property double geoMinLat:   0
    property double geoMaxLat:   0
    property double mapMinValue: 0
    property double mapMaxValue: 0
    property double metersPerPixel: 0
    /// Geographic outline of a survey area to show over the image.
    property var    surveyGeoPolygon: []
    /// Survey outline already projected into raw-image pixels (preferred for
    /// a rotated/oblique photo overlay).
    property var    surveyImagePolygon: []
    /// Survey transect lines already projected into raw-image pixels.
    property var    surveyImageRouteLines: []
    property var    trajectoryPoints: []
    /// YOLO detections as polygons in original preview-image coordinates.
    property var    detectionBoxes: []
    /// Toggle the YOLO box layer independently from the photo/map layers.
    property bool   showDetectionBoxes: true
    /// While true, dragging on the image selects a survey rectangle.
    property bool   regionSelectionActive: false
    property string coordinateActionText: ""
    property bool planningEnabled: false
    property bool planningActive: false
    signal planningToggled(bool enabled)
    property string secondaryCoordinateActionText: ""
    property bool rangeSelectionEnabled: false
    signal rangeSelectionToggled(bool enabled)
    // Selection geometry is stored in original image pixels. Keeping the
    // model in source coordinates makes handles stable across pan/zoom.
    property real   _selectionCX: 0
    property real   _selectionCY: 0
    property real   _selectionW: 0
    property real   _selectionH: 0
    property real   _selectionAngle: 0
    property bool   _selectionVisible: false
    property string _selectionMode: ""
    property string _resizeHandle: ""
    property real   _pressImageX: 0
    property real   _pressImageY: 0
    property real   _pressCenterX: 0
    property real   _pressCenterY: 0
    property real   _pressWidth: 0
    property real   _pressHeight: 0
    property real   _pressAngle: 0
    property real   _pressPointerAngle: 0
    property real   _drawStartX: 0
    property real   _drawStartY: 0
    readonly property real _imageScale: (originalSize.width > 0 && originalSize.height > 0)
                                          ? previewImage.width / originalSize.width : 1.0

    // Reserve space from the actual viewport size, not a fixed pixel budget.
    // This keeps rotated longitude labels and the vertical latitude label
    // clear when the preview card grows or shrinks.
    readonly property real plotLeft:   showGeo ? Math.max(120, Math.min(160, width * 0.11)) : 4
    readonly property real plotRight:  showGeo ? Math.max(175, Math.min(230, width * 0.15)) : 4
    readonly property real plotTop:    showGeo ? 30 : 4
    readonly property real plotBottom: showGeo ? Math.max(140, Math.min(190, height * 0.17)) : 4
    readonly property real _availableW: Math.max(1, width - plotLeft - plotRight)
    readonly property real _availableH: Math.max(1, height - plotTop - plotBottom)
    readonly property real _imageAspect: (originalSize.width > 0 && originalSize.height > 0)
                                          ? originalSize.width / originalSize.height : 16.0 / 9.0
    // The blue plotting frame follows the image aspect ratio. This lets the
    // photo fill the frame exactly at reset zoom without letterboxing or
    // stretching; zooming afterwards crops inside the same frame.
    readonly property real plotWidth:  Math.max(1, Math.min(_availableW, _availableH * _imageAspect))
    readonly property real plotHeight: Math.max(1, plotWidth / _imageAspect)
    readonly property real plotX:      plotLeft + (_availableW - plotWidth) / 2
    readonly property real plotY:      plotTop + (_availableH - plotHeight) / 2
    readonly property real fitZoom: (originalSize.width > 0 && originalSize.height > 0 && plotWidth > 0 && plotHeight > 0)
                                     ? (plotWidth / originalSize.width)
                                     : 1.0

    signal imageClicked(real x, real y, real width, real height)
    signal regionSelected(real x1, real y1, real x2, real y2, real width, real height)
    signal selectionCommitted(var points, real width, real height)
    signal coordinateActionClicked()
    signal secondaryCoordinateActionClicked()
    function resetView() {
        minZoom = Math.max(0.01, fitZoom * 0.05)
        maxZoom = Math.max(0.1, fitZoom * maxZoomFactor)
        // Start at 90% of the fitted view. This keeps the whole overlay
        // visible while making the content feel less edge-to-edge.
        zoom = fitZoom * 0.9
        Qt.callLater(function() {
            flick.contentX = Math.max(0, (previewImage.width - flick.width) / 2)
            flick.contentY = Math.max(0, (previewImage.height - flick.height) / 2)
        })
        markerX = -1
        markerY = -1
    }

    function _selectionPoints() {
        const hw = _selectionW * 0.5
        const hh = _selectionH * 0.5
        const c = Math.cos(_selectionAngle)
        const s = Math.sin(_selectionAngle)
        const local = [[-hw, -hh], [hw, -hh], [hw, hh], [-hw, hh]]
        const points = []
        for (let i = 0; i < local.length; ++i) {
            points.push(Qt.point(_selectionCX + local[i][0] * c - local[i][1] * s,
                                 _selectionCY + local[i][0] * s + local[i][1] * c))
        }
        return points
    }

    function _insideSelection(imageX, imageY, tolerance) {
        if (!_selectionVisible || _selectionW <= 1 || _selectionH <= 1) return false
        const c = Math.cos(-_selectionAngle)
        const s = Math.sin(-_selectionAngle)
        const dx = imageX - _selectionCX
        const dy = imageY - _selectionCY
        const lx = dx * c - dy * s
        const ly = dx * s + dy * c
        return Math.abs(lx) <= _selectionW * 0.5 + tolerance &&
               Math.abs(ly) <= _selectionH * 0.5 + tolerance
    }

    function _hitHandle(imageX, imageY) {
        if (!_selectionVisible) return ""
        const c = Math.cos(-_selectionAngle)
        const s = Math.sin(-_selectionAngle)
        const dx = imageX - _selectionCX
        const dy = imageY - _selectionCY
        const lx = dx * c - dy * s
        const ly = dx * s + dy * c
        const hw = _selectionW * 0.5
        const hh = _selectionH * 0.5
        const tol = Math.max(4.0, 9.0 / Math.max(0.01, _imageScale))
        if (Math.hypot(lx, ly + hh + 24 / Math.max(0.01, _imageScale)) <= tol)
            return "rotate"
        const nearL = Math.abs(lx + hw) <= tol
        const nearR = Math.abs(lx - hw) <= tol
        const nearT = Math.abs(ly + hh) <= tol
        const nearB = Math.abs(ly - hh) <= tol
        if (nearL && nearT) return "tl"
        if (nearR && nearT) return "tr"
        if (nearL && nearB) return "bl"
        if (nearR && nearB) return "br"
        if (nearL) return "left"
        if (nearR) return "right"
        if (nearT) return "top"
        if (nearB) return "bottom"
        return _insideSelection(imageX, imageY, tol) ? "move" : ""
    }

    function _commitSelection() {
        if (_selectionW < 3 || _selectionH < 3) return
        const points = _selectionPoints()
        selectionCommitted(points, _selectionW, _selectionH)
    }

    function _resizeSelection(imageX, imageY) {
        const c = Math.cos(-_pressAngle)
        const s = Math.sin(-_pressAngle)
        const dx = imageX - _pressCenterX
        const dy = imageY - _pressCenterY
        const lx = dx * c - dy * s
        const ly = dx * s + dy * c
        let left = -_pressWidth * 0.5
        let right = _pressWidth * 0.5
        let top = -_pressHeight * 0.5
        let bottom = _pressHeight * 0.5
        const h = _resizeHandle
        if (h === "tl" || h === "left" || h === "bl") left = Math.min(lx, right - 3)
        if (h === "tr" || h === "right" || h === "br") right = Math.max(lx, left + 3)
        if (h === "tl" || h === "top" || h === "tr") top = Math.min(ly, bottom - 3)
        if (h === "bl" || h === "bottom" || h === "br") bottom = Math.max(ly, top + 3)
        const centerLocalX = (left + right) * 0.5
        const centerLocalY = (top + bottom) * 0.5
        _selectionW = right - left
        _selectionH = bottom - top
        _selectionCX = _pressCenterX + centerLocalX * Math.cos(_pressAngle) - centerLocalY * Math.sin(_pressAngle)
        _selectionCY = _pressCenterY + centerLocalX * Math.sin(_pressAngle) + centerLocalY * Math.cos(_pressAngle)
    }

    onOriginalSizeChanged: if (autoFit) Qt.callLater(root.resetView)
    onWidthChanged: if (autoFit) Qt.callLater(root.resetView)
    onHeightChanged: if (autoFit) Qt.callLater(root.resetView)

    Rectangle {
        anchors.fill: parent
        color: "#F8FAFC"
        radius: 10
        border.width: 1
        border.color: "#E4EBF2"
        clip: true

        QGCLabel {
            anchors.centerIn: parent
            text: root.emptyText
            visible: previewImage.status !== Image.Ready || previewImage.source.toString() === ""
            color: "#94A3B8"
        }

        Rectangle {
            id: plotBorder
            visible: root.showGeo
            x: root.plotX
            y: root.plotY
            width: root.plotWidth
            height: root.plotHeight
            color: "transparent"
            border.width: 1.2
            border.color: "#17324D"
            z: 1
        }

        // The Flickable is intentionally anchored to this clipping Item,
        // not to the preview card. plotBorder uses x/y/width/height only.
        Item {
            id: imageClip
            x: root.plotX
            y: root.plotY
            width: root.plotWidth
            height: root.plotHeight
            clip: true

            Flickable {
            id: flick
            anchors.fill: parent
            rotation: 0
            contentWidth:  Math.max(width, previewImage.width)
            contentHeight: Math.max(height, previewImage.height)
            clip: true
            interactive: !root.regionSelectionActive
            boundsBehavior: Flickable.StopAtBounds

            Image {
                id: previewImage
                x: Math.max(0, (flick.width - width) / 2)
                y: Math.max(0, (flick.height - height) / 2)
                width:  Math.max(1, root.originalSize.width * root.zoom)
                height: Math.max(1, root.originalSize.height * root.zoom)
                source: root.source
                rotation: 0
                onSourceChanged: {
                    if (root.source.toString() !== "") {
                        root._selectionVisible = false
                        root.regionSelectionActive = root.rangeSelectionEnabled
                        root.zoom = 1.0
                        root.markerX = -1
                        root.markerY = -1
                    }
                }
                asynchronous: true
                // Cache the decoded source while panning/zooming instead of
                // re-decoding a large RTSP screenshot on every interaction.
                cache: true
                smooth: true
                fillMode: Image.PreserveAspectFit
                onStatusChanged: {
                    if (status === Image.Ready) {
                        root.decodedSize = sourceSize
                        // A regenerated overlay may keep the same output size
                        // while replacing the source image. Reset explicitly so
                        // parameter changes never leave the old 249% zoom.
                        root.resetView()
                    }
                }

                TapHandler {
                    acceptedButtons: Qt.LeftButton
                    onSingleTapped: (eventPoint, button) => {
                        const px = eventPoint.position.x / Math.max(1, previewImage.width)
                        const py = eventPoint.position.y / Math.max(1, previewImage.height)
                        if (px >= 0 && px <= 1 && py >= 0 && py <= 1) {
                            root.markerX = px * root.originalSize.width
                            root.markerY = py * root.originalSize.height
                            root.imageClicked(px * root.originalSize.width,
                                              py * root.originalSize.height,
                                              root.originalSize.width,
                                              root.originalSize.height)
                        }
                    }
                }

                // Crosshair marker at the last clicked image pixel.
                Item {
                    id: clickMarker
                    visible: root.markerX >= 0 && root.markerY >= 0 &&
                             root.originalSize.width > 0 && root.originalSize.height > 0
                    width: 14
                    height: 14
                    x: root.markerX * previewImage.width / Math.max(1, root.originalSize.width) - width / 2
                    y: root.markerY * previewImage.height / Math.max(1, root.originalSize.height) - height / 2

                    Rectangle {
                        anchors.centerIn: parent
                        width: 15
                        height: 15
                        radius: 8
                        color: "transparent"
                        border.width: 2
                        border.color: "#FFFFFF"
                    }
                    Rectangle {
                        anchors.centerIn: parent
                        width: 7
                        height: 7
                        radius: 4
                        color: "#007C8A"
                        border.width: 1
                        border.color: "#FFFFFF"
                    }
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.top: parent.top
                        width: 1
                        height: 5
                        color: "#007C8A"
                    }
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        width: 1
                        height: 5
                        color: "#007C8A"
                    }
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        width: 5
                        height: 1
                        color: "#007C8A"
                    }
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.right: parent.right
                        width: 5
                        height: 1
                        color: "#007C8A"
                    }
                }
            }

            // Survey outline in image coordinates. It is a sibling of the
            // Image and follows the same zoom/pan geometry, while remaining
            // clipped to the plotting frame.
            Canvas {
                id: surveyCanvas
                x: previewImage.x
                y: previewImage.y
                width: previewImage.width
                height: previewImage.height
                // While the editable selection is active the selection canvas
                // owns the frame (and its drag handles); otherwise show the
                // committed survey outline for the planning view.
                visible: !root.regionSelectionActive &&
                         (root.surveyImagePolygon.length >= 3 ||
                          (root.surveyGeoPolygon.length >= 3 &&
                           root.geoMaxLon > root.geoMinLon &&
                           root.geoMaxLat > root.geoMinLat))
                z: 2
                onPaint: {
                    const ctx = getContext("2d")
                    ctx.clearRect(0, 0, width, height)
                    if (!visible) return
                    ctx.beginPath()
                    if (root.surveyImagePolygon.length >= 3) {
                        for (let i = 0; i < root.surveyImagePolygon.length; ++i) {
                            const point = root.surveyImagePolygon[i]
                            if (i === 0) ctx.moveTo(point.x, point.y); else ctx.lineTo(point.x, point.y)
                        }
                    } else {
                        const lonSpan = root.geoMaxLon - root.geoMinLon
                        const latSpan = root.geoMaxLat - root.geoMinLat
                        for (let i = 0; i < root.surveyGeoPolygon.length; ++i) {
                            const geo = root.surveyGeoPolygon[i]
                            const px = (geo.longitude - root.geoMinLon) / lonSpan * width
                            const py = (root.geoMaxLat - geo.latitude) / latSpan * height
                            if (i === 0) ctx.moveTo(px, py); else ctx.lineTo(px, py)
                        }
                    }
                    ctx.closePath()
                    ctx.fillStyle = "rgba(0, 0, 255, 0.10)"
                    ctx.fill()
                    ctx.strokeStyle = "rgba(220, 38, 38, 0.90)"
                    ctx.lineWidth = 1.1
                    ctx.setLineDash([5, 4])
                    ctx.stroke()
                    ctx.setLineDash([])
                }
                Connections {
                    target: root
                    function onSurveyGeoPolygonChanged() { surveyCanvas.requestPaint() }
                    function onSurveyImagePolygonChanged() { surveyCanvas.requestPaint() }
                    function onSurveyImageRouteLinesChanged() { surveyCanvas.requestPaint() }
                    function onGeoMinLonChanged() { surveyCanvas.requestPaint() }
                    function onGeoMaxLonChanged() { surveyCanvas.requestPaint() }
                    function onGeoMinLatChanged() { surveyCanvas.requestPaint() }
                    function onGeoMaxLatChanged() { surveyCanvas.requestPaint() }
                }
                Connections {
                    target: previewImage
                    function onWidthChanged() { surveyCanvas.requestPaint() }
                    function onHeightChanged() { surveyCanvas.requestPaint() }
                }
            }

            // Survey flight track from the generated overlay, including
            // explicit start/end markers in the preview window.
            Canvas {
                id: trajectoryCanvas
                x: previewImage.x
                y: previewImage.y
                width: previewImage.width
                height: previewImage.height
                visible: root.trajectoryPoints.length >= 2
                z: 3
                onPaint: {
                    const ctx = getContext("2d")
                    ctx.clearRect(0, 0, width, height)
                    if (root.trajectoryPoints.length < 2) return
                    const sx = width / Math.max(1, root.originalSize.width)
                    const sy = height / Math.max(1, root.originalSize.height)
                    ctx.strokeStyle = "rgba(20, 20, 20, 0.92)"
                    ctx.lineWidth = 2
                    ctx.lineJoin = "round"
                    ctx.beginPath()
                    for (let i = 0; i < root.trajectoryPoints.length; ++i) {
                        const p = root.trajectoryPoints[i]
                        const x = p.x * sx, y = p.y * sy
                        if (i === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y)
                    }
                    ctx.stroke()
                    const start = root.trajectoryPoints[0]
                    const end = root.trajectoryPoints[root.trajectoryPoints.length - 1]
                    ctx.fillStyle = "#1E9E6A"
                    ctx.beginPath()
                    ctx.moveTo(start.x * sx, start.y * sy - 8)
                    ctx.lineTo(start.x * sx - 7, start.y * sy + 5)
                    ctx.lineTo(start.x * sx + 7, start.y * sy + 5)
                    ctx.closePath()
                    ctx.fill()
                    ctx.fillStyle = "#D64545"
                    ctx.fillRect(end.x * sx - 6, end.y * sy - 6, 12, 12)
                    ctx.strokeStyle = "#FFFFFF"
                    ctx.lineWidth = 1
                    ctx.strokeRect(end.x * sx - 6, end.y * sy - 6, 12, 12)
                }
                Connections {
                    target: root
                    function onTrajectoryPointsChanged() { trajectoryCanvas.requestPaint() }
                }
                Connections {
                    target: previewImage
                    function onWidthChanged() { trajectoryCanvas.requestPaint() }
                    function onHeightChanged() { trajectoryCanvas.requestPaint() }
                }
            }

            // Persistent survey selection. After the first drag the rectangle
            // remains editable: drag the interior to move, drag handles to
            // resize, and use the circular handle to rotate it.
            // YOLO detections. Coordinates are in the uncropped preview
            // image, so the boxes pan and zoom with the photo/map exactly.
            Canvas {
                id: detectionCanvas
                x: previewImage.x
                y: previewImage.y
                width: previewImage.width
                height: previewImage.height
                visible: root.showDetectionBoxes && root.detectionBoxes.length > 0
                z: 6
                onPaint: {
                    const ctx = getContext("2d")
                    ctx.clearRect(0, 0, width, height)
                    const boxes = root.detectionBoxes || []
                    if (boxes.length === 0) return
                    const sx = width / Math.max(1, root.originalSize.width)
                    const sy = height / Math.max(1, root.originalSize.height)
                    ctx.strokeStyle = "#FF3B30"
                    ctx.fillStyle = "rgba(255, 59, 48, 0.10)"
                    ctx.lineWidth = 1.6
                    ctx.setLineDash([])
                    ctx.font = "bold 11px 'Times New Roman'"
                    for (let i = 0; i < boxes.length; ++i) {
                        const box = boxes[i]
                        const points = box.points || []
                        if (points.length < 3) continue
                        ctx.beginPath()
                        for (let j = 0; j < points.length; ++j) {
                            const x = points[j].x * sx
                            const y = points[j].y * sy
                            if (j === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y)
                        }
                        ctx.closePath()
                        ctx.fill()
                        ctx.stroke()
                        const label = box.label || ""
                        if (label.length > 0) {
                            const x = points[0].x * sx
                            const y = points[0].y * sy
                            const textWidth = ctx.measureText(label).width
                            ctx.fillStyle = "#FF3B30"
                            ctx.fillRect(x, Math.max(0, y - 16), textWidth + 8, 16)
                            ctx.fillStyle = "#FFFFFF"
                            ctx.fillText(label, x + 4, Math.max(11, y - 4))
                            ctx.fillStyle = "rgba(255, 59, 48, 0.10)"
                        }
                    }
                }
                Connections {
                    target: root
                    function onDetectionBoxesChanged() { detectionCanvas.requestPaint() }
                    function onShowDetectionBoxesChanged() { detectionCanvas.requestPaint() }
                }
                Connections {
                    target: previewImage
                    function onWidthChanged() { detectionCanvas.requestPaint() }
                    function onHeightChanged() { detectionCanvas.requestPaint() }
                }
            }

            Canvas {
                id: selectionCanvas
                x: previewImage.x
                y: previewImage.y
                width: previewImage.width
                height: previewImage.height
                visible: root.regionSelectionActive && root._selectionVisible
                z: 8
                onPaint: {
                    const ctx = getContext("2d")
                    ctx.clearRect(0, 0, width, height)
                    if (!root._selectionVisible ||
                            root._selectionW <= 0 || root._selectionH <= 0) return
                    const scale = root._imageScale
                    const cx = root._selectionCX * scale
                    const cy = root._selectionCY * scale
                    const sw = root._selectionW * scale
                    const sh = root._selectionH * scale
                    ctx.save()
                    ctx.translate(cx, cy)
                    ctx.rotate(root._selectionAngle)
                    ctx.fillStyle = "rgba(0, 0, 255, 0.10)"
                    ctx.fillRect(-sw / 2, -sh / 2, sw, sh)
                    ctx.strokeStyle = "rgba(220, 38, 38, 0.90)"
                    ctx.lineWidth = 1.1
                    ctx.setLineDash([5, 4])
                    ctx.strokeRect(-sw / 2, -sh / 2, sw, sh)
                    ctx.setLineDash([])
                    const hs = 7
                    ctx.fillStyle = "#FFFFFF"
                    ctx.strokeStyle = "#465A70"
                    ctx.lineWidth = 1.2
                    const handles = [
                        [-sw / 2, -sh / 2], [sw / 2, -sh / 2],
                        [sw / 2, sh / 2], [-sw / 2, sh / 2],
                        [0, -sh / 2], [sw / 2, 0],
                        [0, sh / 2], [-sw / 2, 0]
                    ]
                    for (let i = 0; i < handles.length; ++i) {
                        ctx.fillRect(handles[i][0] - hs / 2, handles[i][1] - hs / 2, hs, hs)
                        ctx.strokeRect(handles[i][0] - hs / 2, handles[i][1] - hs / 2, hs, hs)
                    }
                    // rotation handle
                    const rotY = -sh / 2 - 24
                    ctx.beginPath()
                    ctx.moveTo(0, -sh / 2)
                    ctx.lineTo(0, rotY)
                    ctx.strokeStyle = "rgba(220, 38, 38, 0.75)"
                    ctx.stroke()
                    ctx.beginPath()
                    ctx.arc(0, rotY, 5, 0, Math.PI * 2)
                    ctx.fillStyle = "#FFFFFF"
                    ctx.fill()
                    ctx.strokeStyle = "#465A70"
                    ctx.stroke()
                    ctx.restore()
                }
                Connections {
                    target: root
                    function onRegionSelectionActiveChanged() { selectionCanvas.requestPaint() }
                }
                Connections {
                    target: previewImage
                    function onWidthChanged() { selectionCanvas.requestPaint() }
                    function onHeightChanged() { selectionCanvas.requestPaint() }
                }
            }

            MouseArea {
                x: previewImage.x
                y: previewImage.y
                width: previewImage.width
                height: previewImage.height
                enabled: root.regionSelectionActive
                visible: enabled
                z: 9
                cursorShape: Qt.ArrowCursor
                onPressed: (mouse) => {
                    const scale = Math.max(0.0001, root._imageScale)
                    const ix = mouse.x / scale
                    const iy = mouse.y / scale
                    root._pressImageX = ix
                    root._pressImageY = iy
                    const hit = root._hitHandle(ix, iy)
                    if (hit === "move" || hit === "rotate" ||
                            hit === "tl" || hit === "tr" || hit === "bl" || hit === "br" ||
                            hit === "left" || hit === "right" || hit === "top" || hit === "bottom") {
                        root._selectionMode = hit === "move" ? "move" :
                                              (hit === "rotate" ? "rotate" : "resize")
                        root._resizeHandle = hit
                        root._pressCenterX = root._selectionCX
                        root._pressCenterY = root._selectionCY
                        root._pressWidth = root._selectionW
                        root._pressHeight = root._selectionH
                        root._pressAngle = root._selectionAngle
                        root._pressPointerAngle = Math.atan2(
                                    mouse.y - root._selectionCY * scale,
                                    mouse.x - root._selectionCX * scale)
                    } else {
                        root._selectionMode = "draw"
                        root._drawStartX = ix
                        root._drawStartY = iy
                        root._selectionCX = ix
                        root._selectionCY = iy
                        root._selectionW = 0
                        root._selectionH = 0
                        root._selectionAngle = 0
                        root._selectionVisible = true
                    }
                    selectionCanvas.requestPaint()
                }
                onPositionChanged: (mouse) => {
                    if (!pressed) return
                    const scale = Math.max(0.0001, root._imageScale)
                    const ix = mouse.x / scale
                    const iy = mouse.y / scale
                    if (root._selectionMode === "draw") {
                        root._selectionCX = (root._drawStartX + ix) * 0.5
                        root._selectionCY = (root._drawStartY + iy) * 0.5
                        root._selectionW = Math.abs(ix - root._drawStartX)
                        root._selectionH = Math.abs(iy - root._drawStartY)
                    } else if (root._selectionMode === "move") {
                        root._selectionCX = root._pressCenterX + (ix - root._pressImageX)
                        root._selectionCY = root._pressCenterY + (iy - root._pressImageY)
                    } else if (root._selectionMode === "rotate") {
                        const angle = Math.atan2(mouse.y - root._selectionCY * scale,
                                                 mouse.x - root._selectionCX * scale)
                        root._selectionAngle = root._pressAngle + angle - root._pressPointerAngle
                    } else if (root._selectionMode === "resize") {
                        root._resizeSelection(ix, iy)
                    }
                    selectionCanvas.requestPaint()
                }
                onReleased: {
                    if (root._selectionMode === "draw" &&
                            (root._selectionW < 3 || root._selectionH < 3)) {
                        root._selectionVisible = false
                    }
                    root._selectionMode = ""
                    root._resizeHandle = ""
                    if (root._selectionVisible) root._commitSelection()
                    selectionCanvas.requestPaint()
                }
                onCanceled: {
                    root._selectionMode = ""
                    root._resizeHandle = ""
                    selectionCanvas.requestPaint()
                }
            }
        }
        }

        // Start/end legend for the generated flight track.
        Column {
            id: trajectoryLegend
            visible: root.showGeo || root.trajectoryPoints.length >= 2
            x: root.plotX + root.plotWidth - implicitWidth - 12
            y: root.plotY + 10
            width: implicitWidth
            height: implicitHeight
            spacing: 5
            z: 13
            Row {
                spacing: 7
                Canvas {
                    width: 16; height: 16
                    onPaint: {
                        const ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        ctx.fillStyle = "#1E9E6A"
                        ctx.beginPath()
                        ctx.moveTo(8, 1); ctx.lineTo(1, 14); ctx.lineTo(15, 14); ctx.closePath(); ctx.fill()
                    }
                }
                QGCLabel { text: qsTr("起点"); color: "#102A43"; font.family: "Times New Roman"; font.bold: true; style: Text.Outline; styleColor: "#FFFFFF" }
            }
            Row {
                spacing: 7
                Rectangle { width: 14; height: 14; color: "#D64545"; border.width: 1; border.color: "#FFFFFF" }
                QGCLabel { text: qsTr("终点"); color: "#102A43"; font.family: "Times New Roman"; font.bold: true; style: Text.Outline; styleColor: "#FFFFFF" }
            }
        }

        WheelHandler {
            onWheel: (event) => {
                const oldZoom = root.zoom
                const factor = event.angleDelta.y > 0 ? 1.15 : 0.87
                root.zoom = Math.max(root.minZoom, Math.min(root.maxZoom, root.zoom * factor))
                if (root.zoom !== oldZoom) {
                    // Keep the cursor position roughly stationary while zooming.
                    const px = event.x / Math.max(1, flick.width)
                    const py = event.y / Math.max(1, flick.height)
                    Qt.callLater(function() {
                        flick.contentX = Math.max(0, Math.min(
                            Math.max(0, flick.contentWidth - flick.width),
                            px * previewImage.width - event.x))
                        flick.contentY = Math.max(0, Math.min(
                            Math.max(0, flick.contentHeight - flick.height),
                            py * previewImage.height - event.y))
                    })
                }
            }
        }

        // The image is clipped by Flickable to the plotting frame. Wheel zoom
        // keeps the pointer anchor, matching normal scientific plot behavior.
        PinchHandler {
            target: flick
            minimumRotation: 0
            maximumRotation: 0
            onActiveChanged: {
                if (!active) {
                    root.zoom = Math.max(root.minZoom, Math.min(root.maxZoom, root.zoom * scale))
                }
            }
        }

        Rectangle {
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 8
            visible: !root.captureFrame
            width: 64
            height: 24
            radius: 5
            color: Qt.rgba(0.06, 0.12, 0.17, 0.78)
            border.width: 0
            z: 12

            Text {
                id: zoomLabel
                anchors.centerIn: parent
                text: Math.round(root.zoom / Math.max(0.0001, root.fitZoom) * 100) + "%"
                color: "#E8F4F7"
                font.family: "Times New Roman"
                font.bold: true
                font.pointSize: ScreenTools.smallFontPointSize
            }
        }

        Row {
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            anchors.margins: 8
            visible: !root.captureFrame
            spacing: 8

            QGCLabel {
                text: root.coordinateText
                visible: text !== ""
                color: "#334155"
                font.pointSize: ScreenTools.smallFontPointSize * 1.05
                font.family: "Times New Roman"
                font.bold: true
                style: Text.Outline
                styleColor: "#FFFFFF"
            }

            Switch {
                text: qsTr("规划扫测")
                visible: root.coordinateActionText !== ""
                enabled: root.planningEnabled
                checked: root.planningActive
                onToggled: root.planningToggled(checked)
            }

            Switch {
                text: root.secondaryCoordinateActionText
                visible: root.secondaryCoordinateActionText !== ""
                checked: root.rangeSelectionEnabled
                onToggled: root.rangeSelectionToggled(checked)
            }
        }

        // Dynamic geographic chrome. It is drawn in viewport coordinates so
        // axes and labels remain visible while the raster is zoomed/panned.
        Canvas {
            id: geoCanvas
            anchors.fill: parent
            visible: root.showGeo
            onPaint: {
                const ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                if (!root.showGeo) return

                    const left = root.plotX
                const right = root.plotX + root.plotWidth
                const bottom = root.plotY + root.plotHeight
                const top = root.plotY
                const ticks = 6
                const zoomOut = Math.max(1, root.zoom / Math.max(0.0001, root.fitZoom))
                const lonSpan = root.geoMaxLon - root.geoMinLon
                const latSpan = root.geoMaxLat - root.geoMinLat
                // The visible image fraction follows both zoom and pan, so the
                // tick labels describe the real current viewport.
                const visLeft = Math.max(0, Math.min(1, flick.contentX / Math.max(1, previewImage.width)))
                const visRight = Math.max(0, Math.min(1, (flick.contentX + flick.width) / Math.max(1, previewImage.width)))
                const visTop = Math.max(0, Math.min(1, flick.contentY / Math.max(1, previewImage.height)))
                const visBottom = Math.max(0, Math.min(1, (flick.contentY + flick.height) / Math.max(1, previewImage.height)))
                const lmin = root.geoMinLon + lonSpan * visLeft
                const lmax = root.geoMinLon + lonSpan * visRight
                const bmax = root.geoMaxLat - latSpan * visTop
                const bmin = root.geoMaxLat - latSpan * visBottom

                const axisPx = Math.max(14, Math.min(20, width / 68))
                const titlePx = Math.max(18, Math.min(24, width / 58))
                ctx.font = "bold " + axisPx + "px 'Times New Roman'"
                ctx.fillStyle = "#17324D"
                ctx.strokeStyle = "#17324D"
                ctx.lineWidth = 1.2
                // bottom longitude ticks
                for (let i = 0; i < ticks; ++i) {
                    const t = ticks === 1 ? 0 : i / (ticks - 1)
                    const x = left + t * (right - left)
                    ctx.beginPath(); ctx.moveTo(x, bottom); ctx.lineTo(x, bottom - 5); ctx.stroke()
                    ctx.save()
                    ctx.translate(x, bottom + 10)
                    ctx.rotate(Math.PI / 4)
                    ctx.fillText((lmin + (lmax - lmin) * t).toFixed(6), 0, 0)
                    ctx.restore()
                }
                // left latitude ticks
                for (let i = 0; i < ticks; ++i) {
                    const t = ticks === 1 ? 0 : i / (ticks - 1)
                    const y = top + t * (bottom - top)
                    ctx.beginPath(); ctx.moveTo(left, y); ctx.lineTo(left + 5, y); ctx.stroke()
                    ctx.textAlign = "right"
                    ctx.fillText((bmax - (bmax - bmin) * t).toFixed(6), left - 8, y + axisPx * 0.3)
                    ctx.textAlign = "left"
                }
                ctx.font = "bold " + titlePx + "px 'Times New Roman'"
                // Keep the x label above the rotated tick labels, and let its
                // y position follow the reserved bottom margin.
                const xLabelY = Math.min(height - 10, bottom + 88)
                ctx.fillText("Longitude", (left + right) / 2, xLabelY)
                ctx.save()
                // Place Latitude immediately left of the widest latitude
                // tick, rather than in a fixed empty gutter.
                const latSampleWidth = ctx.measureText("35.761463").width
                const yLabelX = Math.max(8, left - 8 - latSampleWidth - 14)
                ctx.translate(yLabelX, (top + bottom) / 2 + titlePx)
                ctx.rotate(-Math.PI / 2)
                ctx.fillText("Latitude", 0, 0)
                ctx.restore()

                // scale bar, bottom-right, without a white plate
                if (root.metersPerPixel > 0) {
                    const mpp = root.metersPerPixel / Math.max(1, root.zoom / Math.max(0.0001, root.fitZoom))
                    // Keep the scale bar compact; still advance in 10 m steps.
                    let desired = Math.max(10, 70 * mpp)
                    const meters = Math.max(10, Math.round(desired / 10) * 10)
                    const px = meters / mpp
                    const x2 = right - 18
                    const x1 = x2 - px
                    const y = bottom - 32
                    ctx.strokeStyle = "#007C8A"
                    ctx.lineWidth = 3
                    ctx.beginPath(); ctx.moveTo(x1, y); ctx.lineTo(x2, y)
                    ctx.moveTo(x1, y - 8); ctx.lineTo(x1, y)
                    ctx.moveTo(x2, y - 8); ctx.lineTo(x2, y); ctx.stroke()
                    ctx.fillStyle = "#007C8A"
                    ctx.font = "bold 15px 'Times New Roman'"
                    ctx.fillText(Math.round(meters) + " m", x1 + (px - 30) / 2, y - 10)
                }
            }
            Connections {
                target: root
                function onZoomChanged() { geoCanvas.requestPaint() }
                function onGeoMinLonChanged() { geoCanvas.requestPaint() }
                function onGeoMaxLonChanged() { geoCanvas.requestPaint() }
                function onMetersPerPixelChanged() { geoCanvas.requestPaint() }
                function onWidthChanged() { geoCanvas.requestPaint() }
                function onHeightChanged() { geoCanvas.requestPaint() }
            }
            Connections {
                target: flick
                function onContentXChanged() { geoCanvas.requestPaint() }
                function onContentYChanged() { geoCanvas.requestPaint() }
            }
        }

        // Fixed, segmented colour bar for the magnetic range.
        Column {
            visible: root.showGeo && root.mapMaxValue > root.mapMinValue
            x: root.plotX + root.plotWidth + 30
            y: root.plotY
            width: 20
            height: Math.max(80, root.plotHeight)
            Repeater {
                model: root.colorBands
                Rectangle {
                    width: 20
                    height: parent.height / root.colorBands
                    // Vertical bar: high values are at the top.
                    color: root.magColor(root.colorBands - 1 - index, root.colorBands)
                }
            }
        }
        QGCLabel {
            visible: root.showGeo && root.mapMaxValue > root.mapMinValue
            x: root.plotX + root.plotWidth + 41
            y: root.plotY - 30
            text: "B (nT)"
            color: "#17324D"
            font.family: "Times New Roman"
            font.bold: true
            font.pixelSize: 18
        }
        Repeater {
            model: 5
            Rectangle {
                visible: root.showGeo && root.mapMaxValue > root.mapMinValue
                x: root.plotX + root.plotWidth + 43
                y: root.plotY + Math.max(80, root.plotHeight) * index / 4
                width: 7
                height: 1
                color: "#17324D"
            }
        }
        Repeater {
            model: 5
            QGCLabel {
                visible: root.showGeo && root.mapMaxValue > root.mapMinValue
                x: root.plotX + root.plotWidth + 54
                y: root.plotY + Math.max(80, root.plotHeight) * index / 4 - height / 2
                text: String(Math.round((root.mapMaxValue -
                       (root.mapMaxValue - root.mapMinValue) * index / 4) / 10) * 10)
                color: "#17324D"
                font.family: "Times New Roman"
                font.bold: true
                font.pixelSize: 16
            }
        }

        // Fixed north arrow at the top-left of the plotting frame.
        Item {
            visible: root.showGeo
            x: root.plotX + 10
            y: root.plotY + 10
            width: 40
            height: 46
            z: 3

            Canvas {
                anchors.fill: parent
                onPaint: {
                    const ctx = getContext("2d")
                    const cx = width / 2
                    const cy = height / 2 + 2
                    const r = 11
                    ctx.clearRect(0, 0, width, height)
                    ctx.beginPath()
                    ctx.arc(cx, cy, r + 4, 0, Math.PI * 2)
                    ctx.fillStyle = "rgba(255,255,255,0.72)"
                    ctx.fill()
                    ctx.beginPath()
                    ctx.moveTo(cx, cy - r)
                    ctx.lineTo(cx + 6, cy)
                    ctx.lineTo(cx - 6, cy)
                    ctx.closePath()
                    ctx.fillStyle = "#17324D"
                    ctx.fill()
                    ctx.beginPath()
                    ctx.moveTo(cx, cy + r)
                    ctx.lineTo(cx + 6, cy)
                    ctx.lineTo(cx - 6, cy)
                    ctx.closePath()
                    ctx.fillStyle = "#FFFFFF"
                    ctx.fill()
                    ctx.strokeStyle = "#17324D"
                    ctx.lineWidth = 1
                    ctx.stroke()
                    ctx.fillStyle = "#17324D"
                    ctx.font = "bold 12px 'Times New Roman'"
                    ctx.textAlign = "center"
                    ctx.fillText("N", cx, cy - r - 5)
                }
            }
        }
    }
}
