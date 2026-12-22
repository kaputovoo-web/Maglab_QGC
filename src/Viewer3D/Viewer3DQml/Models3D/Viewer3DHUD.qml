pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtLocation
import QtPositioning

import QGC
import QGroundControl
import QGroundControl.FlightMap

/// DJI-style flight HUD for the 3D View.
///
/// All values come from the active Vehicle/FactGroup or the existing
/// SimpleTest singleton. No UDP receiver is created here.
Item {
    id: root
    anchors.fill: parent

    readonly property bool offlineMode: QGroundControl.settingsManager.viewer3DSettings.map3DMode.rawValue === 3
    readonly property var _vehicle: QGroundControl.multiVehicleManager.activeVehicle
    readonly property var _gps: _vehicle ? _vehicle.gps : null
    readonly property var _battery: _vehicle && _vehicle.batteries && _vehicle.batteries.count > 0
                                     ? _vehicle.batteries.get(0) : null
    readonly property var _sensor: SimpleTest
    readonly property var _missionController: (typeof globals !== "undefined" && globals.planMasterControllerFlyView)
                                               ? globals.planMasterControllerFlyView.missionController : null
    readonly property real routeDistance: _missionController ? _missionController.missionTotalDistance : NaN
    readonly property string routeDistanceText: Number.isFinite(routeDistance)
                                                 ? QGroundControl.unitsConversion.metersToAppSettingsHorizontalDistanceUnits(routeDistance).toFixed(2) +
                                                   " " + QGroundControl.unitsConversion.appSettingsHorizontalDistanceUnitsString
                                                 : "--"

    readonly property real rollAngle: _vehicle && _vehicle.roll ? _vehicle.roll.rawValue : NaN
    readonly property real pitchAngle: _vehicle && _vehicle.pitch ? _vehicle.pitch.rawValue : NaN
    readonly property real headingAngle: _vehicle && _vehicle.heading ? _vehicle.heading.rawValue : NaN
    readonly property real groundSpeed: _vehicle && _vehicle.groundSpeed ? _vehicle.groundSpeed.rawValue : NaN
    readonly property real climbRate: _vehicle && _vehicle.climbRate ? _vehicle.climbRate.rawValue : NaN
    readonly property real altitudeRelative: _vehicle && _vehicle.altitudeRelative ? _vehicle.altitudeRelative.rawValue : NaN
    readonly property real altitudeAMSL: _vehicle && _vehicle.altitudeAMSL ? _vehicle.altitudeAMSL.rawValue : NaN
    property real externalAgl: NaN
    readonly property real altitudeAGL: Number.isFinite(externalAgl)
                                        ? externalAgl
                                        : (_vehicle && _vehicle.altitudeAboveTerr ? _vehicle.altitudeAboveTerr.rawValue : NaN)
    readonly property real latitude: _vehicle && _vehicle.coordinate && _vehicle.coordinate.isValid
                                     ? _vehicle.coordinate.latitude : NaN
    readonly property real longitude: _vehicle && _vehicle.coordinate && _vehicle.coordinate.isValid
                                      ? _vehicle.coordinate.longitude : NaN
    readonly property int gpsFix: _gps && _gps.lock ? _gps.lock.rawValue : -1
    readonly property int satelliteCount: _gps && _gps.count ? _gps.count.rawValue : 0
    readonly property real batteryPercent: _battery && _battery.percentRemaining ? _battery.percentRemaining.rawValue : NaN
    readonly property string flightModeText: _vehicle ? _vehicle.flightMode : "--"
    readonly property string flightTimeText: _vehicle && _vehicle.hobbs ? _vehicle.hobbs.rawValue : "--:--:--"
    readonly property string magText: _sensor ? (_sensor.udpListening ? "MAG OK" : "MAG --") : "MAG --"
    readonly property string recText: _sensor ? (_sensor.saveFlag ? "REC" : "IDLE") : "REC --"
    // The horizon stays at the viewport center. The two instrument rails
    // share a symmetrical inset, leaving the FlyView tool strips accessible.
    readonly property real hudScale: offlineMode ? Math.max(0.64, Math.min(1, height / 830, width / 1180)) : 1
    readonly property real railOffset: Math.min(width * 0.27, 436)
    readonly property color panelColor: offlineMode ? "#df081c2b" : "#050a0fe6"
    readonly property color panelEdge: offlineMode ? "#465b9ab1" : "transparent"
    readonly property color okColor: "#62d6a5"
    readonly property color warnColor: "#f0bb57"
    readonly property color errorColor: "#ff7474"
    readonly property color accent: "#56d6e9"
    readonly property color ink: "#e8f4f7"
    readonly property color muted: "#93aab6"

    property real speedDisplay: Number.isFinite(groundSpeed) ? groundSpeed : 0
    property real altitudeDisplay: Number.isFinite(altitudeRelative) ? altitudeRelative : 0
    property real pitchDisplay: Number.isFinite(pitchAngle) ? pitchAngle : 0
    property real rollDisplay: Number.isFinite(rollAngle) ? rollAngle : 0
    property real headingContinuous: Number.isFinite(headingAngle) ? headingAngle : 0
    property string localTimeText: ""

    Behavior on speedDisplay { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
    Behavior on altitudeDisplay { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
    Behavior on pitchDisplay { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
    Behavior on rollDisplay  { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
    Behavior on headingContinuous { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

    onPitchAngleChanged: pitchDisplay = Number.isFinite(pitchAngle) ? pitchAngle : pitchDisplay
    onRollAngleChanged: rollDisplay = Number.isFinite(rollAngle) ? rollAngle : rollDisplay
    onHeadingAngleChanged: {
        if (!Number.isFinite(headingAngle)) {
            headingTape.requestPaint()
            compassCanvas.requestPaint()
            return
        }
        var delta = ((headingAngle - headingContinuous) % 360 + 540) % 360 - 180
        headingContinuous += delta
    }
    onHeadingContinuousChanged: {
        headingTape.requestPaint()
        compassCanvas.requestPaint()
    }
    onPitchDisplayChanged: horizonCanvas.requestPaint()
    onRollDisplayChanged: horizonCanvas.requestPaint()
    onGroundSpeedChanged: speedDisplay = Number.isFinite(groundSpeed) ? groundSpeed : speedDisplay
    onAltitudeRelativeChanged: altitudeDisplay = Number.isFinite(altitudeRelative) ? altitudeRelative : altitudeDisplay
    onSpeedDisplayChanged: speedScale.requestPaint()
    onAltitudeDisplayChanged: altitudeScale.requestPaint()

    function _digits(value, places) {
        return Number.isFinite(value) ? value.toFixed(places) : "--"
    }

    function _headingLabel(value) {
        var h = ((value % 360) + 360) % 360
        if (h < 22.5 || h >= 337.5) return "N"
        if (h < 67.5) return "NE"
        if (h < 112.5) return "E"
        if (h < 157.5) return "SE"
        if (h < 202.5) return "S"
        if (h < 247.5) return "SW"
        if (h < 292.5) return "W"
        return "NW"
    }

    function _gpsText() {
        if (gpsFix >= 6) return "RTK FIX"
        if (gpsFix >= 5) return "RTK FLOAT"
        if (gpsFix >= 3) return "3D FIX"
        if (gpsFix >= 2) return "2D FIX"
        return "NO GPS"
    }

    function _gpsColor() {
        if (gpsFix >= 5) return okColor
        if (gpsFix >= 3) return accent
        return errorColor
    }

    Timer {
        interval: 1000
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: root.localTimeText = Qt.formatDateTime(new Date(), "HH:mm:ss")
    }

    // ---------------------------------------------------------------------
    // Top heading tape
    // ---------------------------------------------------------------------
    Rectangle {
        id: headingTapePanel
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: 64
        width: root.offlineMode ? Math.min(parent.width * 0.52, 498) : Math.min(parent.width * 0.52, 680)
        height: root.offlineMode ? 52 : 66
        radius: 12
        color: root.panelColor
        border.color: root.panelEdge
        border.width: root.offlineMode ? 1 : 0
        opacity: 0.96

        Canvas {
            id: headingTape
            anchors.fill: parent
            anchors.margins: 5

            onPaint: {
                var ctx = getContext("2d")
                var w = width
                var h = height
                var cx = w / 2
                var pixelsPerDegree = w / 100.0
                var heading = root.headingContinuous
                ctx.clearRect(0, 0, w, h)

                ctx.save()
                ctx.beginPath()
                ctx.rect(0, 0, w, h)
                ctx.clip()

                if (root.offlineMode) {
                    ctx.translate(0, -12)
                }
                var first = Math.floor((heading - 55) / 5) * 5
                var last = Math.ceil((heading + 55) / 5) * 5
                for (var angle = first; angle <= last; angle += 5) {
                    var x = cx + (angle - heading) * pixelsPerDegree
                    var norm = ((angle % 360) + 360) % 360
                    var isCardinal = norm % 45 === 0
                    var isMajor = norm % 30 === 0
                    ctx.strokeStyle = isCardinal ? "#6f8d9c" : "#9db4bf"
                    ctx.lineWidth = isCardinal ? 2 : (isMajor ? 1.5 : 1)
                    ctx.beginPath()
                    ctx.moveTo(x, 35)
                    ctx.lineTo(x, isCardinal ? 53 : (isMajor ? 48 : 44))
                    ctx.stroke()

                    if (isCardinal) {
                        ctx.fillStyle = "#e6f5f9"
                        ctx.font = (norm % 90 === 0 ? "bold 13px 'Times New Roman'" : "bold 11px 'Times New Roman'")
                        ctx.textAlign = "center"
                        var label = norm === 0 ? "N" : norm === 45 ? "NE" : norm === 90 ? "E" : norm === 135 ? "SE" : norm === 180 ? "S" : norm === 225 ? "SW" : norm === 270 ? "W" : "NW"
                        ctx.fillText(label, x, 30)
                    }
                }
                ctx.restore()

                // Fixed center pointer.
                ctx.fillStyle = root.accent
                ctx.beginPath()
                ctx.moveTo(cx, 7)
                ctx.lineTo(cx - 7, 0)
                ctx.lineTo(cx + 7, 0)
                ctx.closePath()
                ctx.fill()

                ctx.font = "bold 13px 'Times New Roman'"
                ctx.textAlign = "center"
                var headingText = Math.round(((heading % 360) + 360) % 360) + "°"
                ctx.lineWidth = 3
                ctx.strokeStyle = "#02070b"
                if (root.offlineMode) {
                    ctx.fillStyle = "#0b2534"
                    ctx.fillRect(cx - 25, 9, 50, h - 9)
                    ctx.font = "bold 16px sans-serif"
                    headingText = Number.isFinite(root.headingAngle) ? Math.round((heading % 360 + 360) % 360) % 360 + "°" : "—"
                }
                var baseline = root.offlineMode ? 29 : h - 2
                ctx.strokeText(headingText, cx, baseline)
                ctx.fillStyle = "#f2fbff"
                ctx.fillText(headingText, cx, baseline)
            }
        }
    }

    // ---------------------------------------------------------------------
    // Artificial horizon
    // ---------------------------------------------------------------------
    Rectangle {
        id: horizonPanel
        anchors.centerIn: parent
        anchors.verticalCenterOffset: root.offlineMode ? 0 : -10
        width: 242
        height: width
        scale: root.offlineMode ? root.hudScale * 0.85 : 1
        radius: width / 2
        color: "transparent"
        opacity: 0.96

        Canvas {
            id: horizonCanvas
            anchors.centerIn: parent
            width: parent.width - 18
            height: width
            antialiasing: true

            onPaint: {
                var ctx = getContext("2d")
                var r = width / 2
                ctx.clearRect(0, 0, width, height)
                ctx.save()
                ctx.beginPath()
                ctx.arc(r, r, r - 4, 0, Math.PI * 2)
                ctx.clip()

                ctx.save()
                ctx.translate(r, r)
                ctx.rotate(-root.rollDisplay * Math.PI / 180)

                var pitchOffset = Math.max(-r, Math.min(r,
                                      root.pitchDisplay * r * (root.offlineMode ? 0.022 : 1.5 / 90)))
                if (root.offlineMode) {
                    ctx.fillStyle = "rgba(3,24,39,0.23)"
                    ctx.fillRect(-r, -r, r * 2, r * 2)
                    ctx.fillStyle = "rgba(5,20,27,0.20)"
                    ctx.fillRect(-r, pitchOffset, r * 2, r - pitchOffset)
                }

                ctx.strokeStyle = "#e6f7ff"
                ctx.lineWidth = 3
                ctx.beginPath()
                ctx.moveTo(-r * 1.35, pitchOffset)
                ctx.lineTo(r * 1.35, pitchOffset)
                ctx.stroke()

                // Pitch ladder.
                ctx.lineWidth = 1.5
                ctx.strokeStyle = "#b9dce8"
                var step = r * 0.22
                for (var i = -3; i <= 3; i++) {
                    if (i === 0) continue
                    var y = pitchOffset - i * step
                    ctx.beginPath()
                    ctx.moveTo(-r * 0.36, y)
                    ctx.lineTo(r * 0.36, y)
                    ctx.stroke()
                    ctx.fillStyle = "#e8f6ff"
                    ctx.font = root.offlineMode ? "bold 12px sans-serif" : "9px 'Times New Roman'"
                    ctx.fillText((root.offlineMode ? i * 10 : Math.abs(i * 10)) + "°",
                                 r * (root.offlineMode ? 0.41 : 0.34), y + 3)
                }
                ctx.restore()

                if (root.offlineMode) {
                    ctx.save()
                    ctx.translate(r, r)
                    for (var tick = -60; tick <= 60; tick += 10) {
                        ctx.save()
                        ctx.rotate(tick * Math.PI / 180)
                        ctx.strokeStyle = tick === 0 ? "#ffc16c" : "#c4e8ec"
                        ctx.lineWidth = tick % 30 === 0 ? 3 : 1.5
                        ctx.beginPath()
                        ctx.moveTo(0, 5 - r)
                        ctx.lineTo(0, (tick % 30 === 0 ? 16 : 11) - r)
                        ctx.stroke()
                        ctx.restore()
                    }
                    ctx.restore()
                }
                ctx.strokeStyle = "#4bacc4"
                ctx.lineWidth = 2.5
                ctx.beginPath()
                ctx.arc(r, r, r - (root.offlineMode ? 6 : 3), 0, Math.PI * 2)
                ctx.stroke()

                // Fixed aircraft symbol.
                ctx.strokeStyle = "#f2a33c"
                ctx.lineWidth = 2.5
                ctx.beginPath()
                ctx.moveTo(r - 46, r)
                ctx.lineTo(r - 16, r)
                ctx.lineTo(r - 8, r - 7)
                ctx.lineTo(r, r)
                ctx.lineTo(r + 8, r - 7)
                ctx.lineTo(r + 16, r)
                ctx.lineTo(r + 46, r)
                ctx.stroke()
                ctx.fillStyle = "#f2a33c"
                ctx.beginPath()
                ctx.arc(r, r, 2.5, 0, Math.PI * 2)
                ctx.fill()
                ctx.restore()

                if (root.offlineMode) {
                    ctx.fillStyle = "#092132"
                    ctx.fillRect(r - 75, r + 64, 150, 20)
                    ctx.fillStyle = "#e1f6ff"
                    ctx.font = "bold 12px sans-serif"
                    ctx.textAlign = "center"
                    var pitch = Number.isFinite(root.pitchAngle) ? root._digits(root.pitchAngle, 1) + "°" : "—"
                    var roll = Number.isFinite(root.rollAngle) ? root._digits(root.rollAngle, 1) + "°" : "—"
                    ctx.fillText("P " + pitch + "    R " + roll, r, r + 78)
                }
            }
        }
    }

    component Caption: Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        color: root.muted
        font.pixelSize: 13
    }
    component Value: Caption {
        color: root.ink
        font.pixelSize: 27
        font.bold: true
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: 15
    }

    component FlightReadout: Column {
        id: readout
        required property string upperLabel
        required property string upperValue
        required property string lowerLabel
        required property string lowerValue
        property string clearance: ""
        anchors.centerIn: parent
        width: 108
        spacing: 7

        Caption { text: readout.upperLabel }
        Value { text: readout.upperValue }
        Rectangle { width: 84; height: 1; anchors.horizontalCenter: parent.horizontalCenter; color: "#35515f" }
        Caption { text: readout.lowerLabel }
        Value { text: readout.lowerValue; color: root.accent; font.pixelSize: 22 }
        Caption { text: readout.clearance; visible: text.length > 0; color: root.warnColor }
    }

    // ---------------------------------------------------------------------
    // Left speed tape
    // ---------------------------------------------------------------------
    Rectangle {
        id: speedPanel
        anchors.right: root.offlineMode ? parent.horizontalCenter : horizonPanel.left
        anchors.rightMargin: root.offlineMode ? root.railOffset - width / 2 : 34
        scale: root.hudScale
        anchors.verticalCenter: parent.verticalCenter
        width: root.offlineMode ? 148 : Math.min(136, parent.width * 0.17)
        height: 216
        radius: 10
        color: root.panelColor
        border.color: root.panelEdge
        border.width: root.offlineMode ? 1 : 0

        Canvas {
            id: speedScale
            visible: !root.offlineMode || Number.isFinite(root.groundSpeed)
            anchors.left: parent.left
            anchors.leftMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            width: 16
            height: 170
            onPaint: {
                var ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                ctx.strokeStyle = "#9eb5c2"
                ctx.lineWidth = 1
                ctx.beginPath()
                ctx.moveTo(width - 1, 8)
                ctx.lineTo(width - 1, height - 8)
                ctx.stroke()
                for (var i = 0; i <= 8; i++) {
                    var y = 8 + i * (height - 16) / 8
                    ctx.beginPath()
                    ctx.moveTo(width - (i % 4 === 0 ? 12 : 7), y)
                    ctx.lineTo(width - 1, y)
                    ctx.stroke()
                }
                var speed = Number.isFinite(root.speedDisplay) ? Math.min(1, Math.max(0, root.speedDisplay / 25)) : 0
                var markerY = height - 8 - speed * (height - 16)
                ctx.fillStyle = root.accent
                ctx.beginPath()
                ctx.moveTo(1, markerY - 5)
                ctx.lineTo(10, markerY)
                ctx.lineTo(1, markerY + 5)
                ctx.closePath()
                ctx.fill()
            }
        }
        FlightReadout {
            visible: root.offlineMode
            upperLabel: qsTr("地速 · m/s")
            upperValue: Number.isFinite(root.groundSpeed) ? root._digits(root.speedDisplay, 1) : "—"
            lowerLabel: qsTr("升降率 · m/s")
            lowerValue: Number.isFinite(root.climbRate) ? (root.climbRate > 0 ? "+" : "") + root._digits(root.climbRate, 1) : "—"
        }
        Column {
            visible: !root.offlineMode
            anchors.centerIn: parent
            spacing: 4
            Text { text: "SPD"; color: root.muted; font.family: "Times New Roman"; font.pixelSize: 10 }
            Text {
                text: root._digits(root.speedDisplay, 1)
                color: root.ink
                font.family: "Times New Roman"
                font.pixelSize: 26
                font.bold: true
                style: Text.Outline
                styleColor: "#02070b"
            }
            Text { text: "m/s"; color: root.muted; font.family: "Times New Roman"; font.pixelSize: 10 }
            Rectangle { width: 72; height: 1; color: "#35515f" }
            Text { text: "VS"; color: root.muted; font.family: "Times New Roman"; font.pixelSize: 10 }
            Text {
                text: (Number.isFinite(root.climbRate) && root.climbRate >= 0 ? "+" : "") +
                      root._digits(root.climbRate, 1)
                color: root.accent
                font.family: "Times New Roman"
                font.pixelSize: 18
                font.bold: true
            }
            Text { text: "m/s"; color: root.muted; font.family: "Times New Roman"; font.pixelSize: 10 }
        }
    }

    // ---------------------------------------------------------------------
    // Right altitude tape
    // ---------------------------------------------------------------------
    Rectangle {
        id: altitudePanel
        anchors.left: root.offlineMode ? parent.horizontalCenter : horizonPanel.right
        anchors.leftMargin: root.offlineMode ? root.railOffset - width / 2 : 34
        scale: root.hudScale
        anchors.verticalCenter: parent.verticalCenter
        width: root.offlineMode ? 148 : Math.min(144, parent.width * 0.16)
        height: 216
        radius: 10
        color: root.panelColor
        border.color: root.panelEdge
        border.width: root.offlineMode ? 1 : 0

        Canvas {
            id: altitudeScale
            visible: !root.offlineMode || Number.isFinite(root.altitudeRelative)
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            width: 50
            height: 170
            onPaint: {
                var ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                ctx.strokeStyle = "#9eb5c2"
                ctx.lineWidth = 1
                ctx.beginPath()
                ctx.moveTo(width - 1, 8)
                ctx.lineTo(width - 1, height - 8)
                ctx.stroke()
                for (var i = 0; i <= 8; i++) {
                    var y = 8 + i * (height - 16) / 8
                    ctx.beginPath()
                    ctx.moveTo(width - (i % 4 === 0 ? 13 : 8), y)
                    ctx.lineTo(width - 1, y)
                    ctx.stroke()
                }
                var alt = Number.isFinite(root.altitudeDisplay) ? Math.min(1, Math.max(0, root.altitudeDisplay / 200)) : 0
                var markerY = height - 8 - alt * (height - 16)
                ctx.fillStyle = root.accent
                ctx.beginPath()
                ctx.moveTo(width - 1, markerY - 5)
                ctx.lineTo(width - 10, markerY)
                ctx.lineTo(width - 1, markerY + 5)
                ctx.closePath()
                ctx.fill()
                if (root.offlineMode) return
                ctx.font = "bold 10px 'Times New Roman'"
                ctx.textAlign = "left"
                ctx.lineWidth = 3
                ctx.strokeStyle = "#02070b"
                ctx.strokeText(root._digits(root.altitudeDisplay, 0) + "m", 2, markerY - 7)
                ctx.fillStyle = "#f2fbff"
                ctx.fillText(root._digits(root.altitudeDisplay, 0) + "m", 2, markerY - 7)
            }
        }
        FlightReadout {
            visible: root.offlineMode
            upperLabel: qsTr("相对高度 · m")
            upperValue: Number.isFinite(root.altitudeRelative) ? root._digits(root.altitudeDisplay, 1) : "—"
            lowerLabel: qsTr("海拔 · m")
            lowerValue: Number.isFinite(root.altitudeAMSL) ? root._digits(root.altitudeAMSL, 1) : "—"
            clearance: qsTr("离地 %1 m").arg(Number.isFinite(root.altitudeAGL) ? root._digits(root.altitudeAGL, 1) : "—")
        }
        Column {
            visible: !root.offlineMode
            anchors.centerIn: parent
            spacing: 4
            Text { text: "ALT"; color: root.muted; font.family: "Times New Roman"; font.pixelSize: 10 }
            Text {
                text: root._digits(root.altitudeDisplay, 1)
                color: root.ink
                font.family: "Times New Roman"
                font.pixelSize: 26
                font.bold: true
                style: Text.Outline
                styleColor: "#02070b"
            }
            Text { text: "m / TAKEOFF"; color: root.muted; font.family: "Times New Roman"; font.pixelSize: 8 }
            Rectangle { width: 86; height: 1; color: "#35515f" }
            Text { text: "ASL"; color: root.muted; font.family: "Times New Roman"; font.pixelSize: 10 }
            Text {
                text: root._digits(root.altitudeAMSL, 1)
                color: root.ink
                font.family: "Times New Roman"
                font.pixelSize: 18
            }
            Text { text: "m"; color: root.muted; font.family: "Times New Roman"; font.pixelSize: 8 }
            Text { text: "AGL " + root._digits(root.altitudeAGL, 1) + " m"; color: root.warnColor; font.family: "Times New Roman"; font.pixelSize: 10 }
        }
    }

    // ---------------------------------------------------------------------
    // Bottom compass
    // ---------------------------------------------------------------------
    Canvas {
        id: compassCanvas
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.horizontalCenterOffset: root.offlineMode ? -root.railOffset : 0
        scale: root.hudScale
        anchors.bottom: statusBar.top
        anchors.bottomMargin: 8
        width: 96
        height: 96
        antialiasing: true

        onPaint: {
            var ctx = getContext("2d")
            var r = width / 2
            ctx.clearRect(0, 0, width, height)
            ctx.fillStyle = "#000000"
            ctx.beginPath()
            ctx.arc(r, r, r - 2, 0, Math.PI * 2)
            ctx.fill()
            ctx.strokeStyle = "#a7d7e6"
            ctx.lineWidth = 3
            ctx.stroke()

            var heading = root.headingContinuous
            for (var a = 0; a < 360; a += 15) {
                var rad = (a - heading) * Math.PI / 180
                var outer = r - 10
                var inner = a % 45 === 0 ? r - 22 : r - 17
                var sx = r + Math.sin(rad) * inner
                var sy = r - Math.cos(rad) * inner
                var ex = r + Math.sin(rad) * outer
                var ey = r - Math.cos(rad) * outer
                ctx.strokeStyle = a % 90 === 0 ? "#6d8794" : "#9db4bf"
                ctx.lineWidth = a % 90 === 0 ? 2 : 1
                ctx.beginPath()
                ctx.moveTo(sx, sy)
                ctx.lineTo(ex, ey)
                ctx.stroke()
                if (a % 90 === 0) {
                    ctx.fillStyle = a === 0 ? "#d94b4b" : "#e8f4f7"
                    ctx.font = "bold 9px 'Times New Roman'"
                    ctx.textAlign = "center"
                    ctx.fillText(a === 0 ? "N" : a === 90 ? "E" : a === 180 ? "S" : "W",
                                 r + Math.sin(rad) * (r - 11),
                                 r - Math.cos(rad) * (r - 11) + 3)
                }
            }

            // Heading pointer.
            ctx.fillStyle = root.accent
            ctx.beginPath()
            ctx.moveTo(r, 10)
            ctx.lineTo(r - 6, 22)
            ctx.lineTo(r + 6, 22)
            ctx.closePath()
            ctx.fill()

            ctx.fillStyle = root.ink
            ctx.font = "bold 12px 'Times New Roman'"
            ctx.textAlign = "center"
            var value = Math.round(((heading % 360) + 360) % 360) % 360 + "°"
            ctx.fillText(root.offlineMode && !Number.isFinite(root.headingAngle) ? "—" : value, r, r + 5)
        }
    }

    // ---------------------------------------------------------------------
    // Mini map
    // ---------------------------------------------------------------------
    Rectangle {
        id: miniMapFrame
        anchors.right: parent.right
        anchors.rightMargin: 14
        anchors.bottom: statusBar.top
        anchors.bottomMargin: 64
        width: Math.min(210, parent.width * 0.25)
        height: 132
        radius: 10
        color: root.panelColor
        border.color: root.panelEdge
        border.width: root.offlineMode ? 1 : 0
        clip: true
        visible: !root.offlineMode && parent.width >= 900 && parent.height >= 760

        FlightMap {
            id: miniMap
            anchors.fill: parent
            anchors.margins: 2
            mapName: "HUDMiniMap"
            center: root.latitude !== undefined && Number.isFinite(root.latitude)
                    ? QtPositioning.coordinate(root.latitude, root.longitude)
                    : QtPositioning.coordinate(0, 0)
            zoomLevel: 15
            allowVehicleLocationCenter: false

            MapQuickItem {
                coordinate: miniMap.center
                anchorPoint.x: 14
                anchorPoint.y: 14
                sourceItem: Item {
                    width: 28
                    height: 28
                    Image {
                        anchors.centerIn: parent
                        width: 24
                        height: 24
                        source: "/InstrumentValueIcons/drone.svg"
                        fillMode: Image.PreserveAspectFit
                        rotation: Number.isFinite(root.headingAngle) ? root.headingAngle : 0
                    }
                }
            }
        }

        Text {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.margins: 6
            text: "MAP"
            color: "#93aab6"
            font.family: root.offlineMode ? "Helvetica Neue" : "Times New Roman"
            font.pixelSize: root.offlineMode ? 10 : 8
            font.bold: true
        }
    }

    // ---------------------------------------------------------------------
    // Bottom status bar
    // ---------------------------------------------------------------------
    Rectangle {
        id: statusBar
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: root.offlineMode ? 40 : 34
        color: root.panelColor
        border.color: root.panelEdge
        border.width: root.offlineMode ? 1 : 0

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            spacing: 12

            Repeater {
                model: [
                    { "label": root.offlineMode ? qsTr("纬度") : "LAT", "value": root._digits(root.latitude, 6), "color": root.ink },
                    { "label": root.offlineMode ? qsTr("经度") : "LON", "value": root._digits(root.longitude, 6), "color": root.ink },
                    { "label": root.offlineMode ? qsTr("飞行时间") : "FLIGHT TIME", "value": root.flightTimeText, "color": root.ink },
                    { "label": root.offlineMode ? qsTr("航线距离") : "ROUTE DIST", "value": root.routeDistanceText, "color": root.accent }
                ]

                ColumnLayout {
                    id: field
                    required property var modelData
                    Layout.preferredWidth: root.offlineMode ? 1 : -1
                    Layout.fillWidth: true
                    spacing: 0
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: field.modelData.label
                        color: root.muted
                        font.family: root.offlineMode ? "Helvetica Neue" : "Times New Roman"
                        font.pixelSize: root.offlineMode ? 10 : 8
                    }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: field.modelData.value
                        color: field.modelData.color
                        font.family: root.offlineMode ? "Helvetica Neue" : "Times New Roman"
                        font.pixelSize: root.offlineMode ? 13 : 10
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                    }
                }
            }
        }
    }

    // Keep the HUD out of the way of the existing 3D camera controls.
    Component.onCompleted: {
        headingTape.requestPaint()
        horizonCanvas.requestPaint()
        compassCanvas.requestPaint()
    }
}
