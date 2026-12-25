pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QGroundControl
import QGC

// Read-only HUD. The native flight toolbar, guided workflow and warnings remain above it.
Item {
    id: hud
    anchors.fill: parent
    property real externalAgl: NaN
    property var bridge: null
    property var missionProgress: null
    readonly property var frame: bridge ? bridge.displayFrame : ({})
    readonly property var vehicle: QGroundControl.multiVehicleManager.activeVehicle
    readonly property bool recorded: frame.source === "DEMO" || frame.source === "REPLAY"
    readonly property bool live: !!vehicle && !recorded && !vehicle.vehicleLinkManager.communicationLost
    readonly property bool fresh: live && frame.valid === true
    readonly property real pitch: recorded ? (frame.pitch ?? NaN) : fresh ? vehicle.pitch.rawValue : NaN
    readonly property real roll: recorded ? (frame.roll ?? NaN) : fresh ? vehicle.roll.rawValue : NaN
    readonly property real heading: recorded ? (frame.heading ?? NaN) : fresh ? vehicle.heading.rawValue : NaN
    readonly property real speed: recorded ? (frame.speed ?? NaN) : fresh ? vehicle.groundSpeed.rawValue : NaN
    readonly property real relative: recorded ? (frame.relative ?? NaN) : fresh ? vehicle.altitudeRelative.rawValue : NaN
    readonly property real altitude: recorded ? (frame.alt ?? NaN) : fresh ? vehicle.altitudeAMSL.rawValue : NaN
    readonly property real vs: fresh ? vehicle.climbRate.rawValue : NaN
    readonly property real scaleFactor: Math.max(.78, Math.min(1.3, height / 860, width / 1260))
    // Keep both tapes symmetric about the horizon, including while resizing the video.
    readonly property size dock: bridge?.cameraDockSize ?? Qt.size(0, 0)
    readonly property real tapeRoom: width / 2 - dock.width - 58 * scaleFactor - 7
    readonly property bool dockAtTape: dock.height + 145 * scaleFactor > height / 2
    readonly property bool compactTapes: dockAtTape && tapeRoom < horizon.width / 2 + 58 * scaleFactor + 6
    readonly property real side: Math.min(580, width * .258, dockAtTape && !compactTapes ? tapeRoom : width)
    readonly property real bearing: fresh ? vehicle.headingToNextWP.rawValue : NaN
    readonly property real home: fresh ? vehicle.headingToHome.rawValue : NaN
    readonly property bool valid: Number.isFinite(pitch) && Number.isFinite(roll)
    MagTwinTheme { id: theme }
    function num(v, places = 1) { return theme.number(v, places) }
    function wrap(a) { return (a % 360 + 360) % 360 }
    function underModeMenu(item) {
        const bounds = frame.modeBounds
        if (!bounds) return false
        const w = item.width * item.scale / 2, h = item.height * item.scale / 2
        const cx = item.x + item.width / 2, cy = item.y + item.height / 2
        return bounds.left < cx + w && bounds.right > cx - w && bounds.top < cy + h && bounds.bottom > cy - h
    }
    function textAt(c, value, x, y) {
        c.lineWidth = 3
        c.strokeStyle = "#83091624"
        c.strokeText(value, x, y)
        c.fillText(value, x, y)
    }
    function line(c, x1,y1,x2,y2, color, w) {
        c.strokeStyle = color
        c.lineWidth = w
        c.beginPath()
        c.moveTo(x1,y1)
        c.lineTo(x2,y2)
        c.stroke()
    }
    onPitchChanged: if (horizon.visible) horizon.requestPaint()
    onRollChanged: if (horizon.visible) horizon.requestPaint()
    onHeadingChanged: tape.requestPaint()
    onBearingChanged: tape.requestPaint()
    onHomeChanged: tape.requestPaint()

    Canvas {
        id: horizon
        visible: hud.frame.attitudeVisible !== false && !hud.frame.reviewOpen && !hud.underModeMenu(horizon)
        onVisibleChanged: if (visible) requestPaint()
        objectName: "magTwinHorizon"
        anchors.centerIn: parent
        anchors.alignWhenCentered: false
        width: Math.max(138, Math.min(hud.height*.25, hud.width*.26, 340))
        height: width
        antialiasing: true
        onPaint: {
            const c = getContext("2d")
            c.clearRect(0,0,width,height)
            c.save()
            c.translate(width/2,height/2)
            c.scale(width/230,width/230)
            c.textAlign = "center"
            c.fillStyle = "#f2f8fc"
            c.font = "bold 12px sans-serif"
            const rad = Math.PI/180
            if (hud.valid) {
                c.save()
                c.beginPath()
                c.rect(-102,-68,204,132)
                c.clip()
                c.rotate(-hud.roll*rad)
                for (let a=-90; a<=90; a+=5) {
                    const y = (hud.pitch-a)*3.6
                    if (Math.abs(y)>106) continue
                    const len = a===0 ? 102 : a%10===0 ? 37 : 17
                    const ink = a===0 ? "#ffffff" : "#cceff4"
                    hud.line(c,-len,y,len,y,"#85051d32",3.5)
                    hud.line(c,-len,y,len,y,ink,a===0?2:1.25)
                    if (a && a%10===0) hud.textAt(c,a+"°",len+19,y+4)
                }
                c.restore()
                for (const a of [-60,-45,-30,-20,-10,0,10,20,30,45,60]) {
                    c.save()
                    c.rotate(a*rad)
                    hud.line(c,0,-108,0,a%30===0?-96:-102,"#e6ffff",2)
                    c.restore()
                }
                c.beginPath()
                c.arc(0,0,108,-Math.PI*5/6,-Math.PI/6)
                c.strokeStyle="#bbd3f5ff"
                c.lineWidth=1
                c.stroke()
                c.save()
                c.rotate(-hud.roll*rad)
                c.fillStyle="#ffb340"
                c.beginPath()
                c.moveTo(0,-94); c.lineTo(-5,-84); c.lineTo(5,-84); c.fill()
                c.restore()
                hud.textAt(c,"P "+hud.num(hud.pitch)+"°    R "+hud.num(hud.roll)+"°",0,83)
            } else {
                hud.textAt(c,qsTr("姿态不可用"),0,37)
            }
            c.beginPath()
            c.moveTo(-42,0); c.lineTo(-13,0); c.lineTo(-6,6); c.lineTo(0,0)
            c.lineTo(6,6); c.lineTo(13,0); c.lineTo(42,0)
            c.strokeStyle="#7f00121f"; c.lineWidth=6; c.stroke()
            c.strokeStyle="#ffb340"; c.lineWidth=3; c.stroke()
            c.restore()
        }
    }
    // Reuse the toolbar's reserved progress row. Keep the lower edge fixed so
    // the scene controls and heading tape never compete for space on small screens.
    Item {
        id: navigation
        objectName: "magTwinNavigation"
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.max(52, (hud.bridge?.toolbarInset ?? 0) + 3) - (mission.visible ? 21 : 0)
        width: Math.min(parent.width * (parent.width < 900 ? 0.62 : 0.46), 570)
        height: mission.visible ? 63 : 42
        Canvas {
            id: tape
            width: parent.width
            height: 42
            onWidthChanged: requestPaint()
            onPaint: {
                const c = getContext("2d"), h = hud.heading, mid = width / 2
                c.clearRect(0, 0, width, height)
                c.textAlign = "center"
                c.lineJoin = "round"
                c.fillStyle = "#f1fbff"
                c.font = "bold 11px sans-serif"
                if (Number.isFinite(h)) {
                    const cardinal = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
                    for (let a = Math.floor((h - 50) / 5) * 5; a < h + 50; a += 5) {
                        const x = mid + (a - h) * width / 98, v = hud.wrap(a)
                        if (x < 1 || x > width - 1 || Math.abs(mid - x) < 33) continue
                        const y = v % 10 ? 35 : 30
                        hud.line(c, x, 41, x, y, "#90072237", 3)
                        hud.line(c, x, 40, x, y, "#e1f7ff", 1.3)
                        if (x < 13 || x > width - 13 || Math.abs(mid - x) < 41) continue
                        if (v % 45 === 0) hud.textAt(c, cardinal[v / 45], x, 25)
                        else if (v % 30 === 0) hud.textAt(c, v, x, 25)
                    }
                    // Use a separate lane above the labels for home and the next waypoint.
                    const marker = a => Math.max(7, Math.min(width - 7, mid + (hud.wrap(a - h + 180) - 180) * width / 98))
                    const homeX = marker(hud.home)
                    if (Number.isFinite(hud.home)) {
                        c.fillStyle = "#ffca72"
                        hud.textAt(c, "H", homeX, 10)
                    }
                    if (Number.isFinite(hud.bearing)) {
                        const x = marker(hud.bearing)
                        c.fillStyle = "#64f5da"
                        if (Math.abs(homeX - x) < 13) {
                            // Preserve the true marker position when home and waypoint coincide.
                            hud.line(c, x, 12, x, 15, "#64f5da", 3)
                        } else {
                            hud.textAt(c, "▼", x, 10)
                        }
                    }
                }
                c.fillStyle = "#72ffe5"
                c.font = "bold 20px sans-serif"
                hud.textAt(c, Number.isFinite(h) ? String(hud.wrap(Math.round(h))).padStart(3, "0") + "°" : "—", mid, 30)
                hud.line(c, mid, 42, mid, 33, "#99062637", 4)
                hud.line(c, mid, 41, mid, 34, "#72ffe5", 2)
            }
        }
        RowLayout {
            id: mission
            objectName: "magTwinMission"
            visible: !!hud.missionProgress
            anchors.top: tape.bottom
            anchors.bottom: parent.bottom
            width: parent.width
            spacing: 10
            readonly property real percent: hud.missionProgress?.progressValue ?? 0
            readonly property color tint: hud.missionProgress?.statusColor ?? theme.accent
            Text {
                color: theme.ink
                font.pixelSize: 11
                font.weight: Font.Medium
                style: Text.Outline
                styleColor: "#ad042134"
                text: {
                    const progress = hud.missionProgress
                    if (!progress) return ""
                    if (progress.failed) return progress.statusText === "cancelled" ? qsTr("已取消") : qsTr("执行失败")
                    if (progress.paused) return qsTr("已暂停")
                    if (progress.complete) return qsTr("已完成")
                    const duration = progress.record?.duration
                    if (duration && duration !== "--:--:--") return qsTr("已执行 %1").arg(duration)
                    return progress.active ? qsTr("执行中") : qsTr("任务")
                }
            }
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 3
                radius: 1.5
                color: "#79032236"
                Rectangle {
                    height: parent.height
                    width: parent.width * mission.percent / 100
                    radius: parent.radius
                    color: mission.tint
                    Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        x: parent.width - width / 2
                        width: 7
                        height: 7
                        radius: 4
                        color: "#f2fffd"
                        border.color: "#0b5264"
                    }
                }
            }
            Text {
                text: Math.round(mission.percent) + "%"
                color: theme.ink
                font.family: theme.digits
                font.bold: true
                font.pixelSize: 12
                style: Text.Outline
                styleColor: "#ad042134"
            }
        }
    }
    component Strip: Item {
        id: strip
        required property bool leftSide
        visible: hud.frame.flightTapesVisible !== false
                 && (leftSide ? !hud.frame.reviewOpen && !hud.underModeMenu(strip) : !hud.frame.panelOpen)
        readonly property real value: leftSide ? hud.speed : hud.relative
        readonly property real spacing: leftSide ? 1 : 5
        property real trend: 0
        property real previous: NaN
        onVisibleChanged: {
            // Don't compute a speed trend across the time the strip was hidden.
            previous = NaN
            trend = NaN
        }
        anchors.centerIn: parent
        anchors.verticalCenterOffset: hud.compactTapes ?
            Math.min(29 * hud.scaleFactor, hud.height / 2 - hud.dock.height - 62 * hud.scaleFactor) : 29 * hud.scaleFactor
        anchors.horizontalCenterOffset: leftSide ? -hud.side : hud.side
        width: 116
        height: 224
        scale: hud.scaleFactor
        Timer {
            interval: 500
            repeat: true
            running: strip.visible
            onTriggered: {
                strip.trend = strip.leftSide ? (strip.value - strip.previous)*2 : hud.vs
                strip.previous = strip.value
            }
        }
        Rectangle {
            anchors.fill: parent
            radius: theme.radius
            gradient: Gradient {
                GradientStop { position: 0; color: theme.clear }
                GradientStop { position: .45; color: "#61071f30" }
                GradientStop { position: .82; color: "#54071f30" }
                GradientStop { position: 1; color: theme.clear }
            }
        }
        Item {
            anchors.fill: parent
            clip: true
            visible: !hud.compactTapes
            Repeater {
                model: Number.isFinite(strip.value) ? 13 : 0
                delegate: Item {
                    id: mark
                    required property int index
                    readonly property real n: Math.floor(strip.value/strip.spacing)+index-6
                    visible: y>9 && y<155 && (!strip.leftSide || n>=0)
                    y: 83+(strip.value/strip.spacing-n)*15
                    width: strip.width
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.horizontalCenterOffset: strip.leftSide ? 44 : -44
                        width: mark.n%2 ? 8 : 15
                        height: 1
                        color: theme.ink
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: mark.n%2===0 && Math.abs(mark.y - 83) > 24
                        font.family: theme.digits
                        font.pixelSize: 12
                        color: theme.ink
                        text: hud.num(mark.n*strip.spacing,0)
                        style: Text.Outline
                        styleColor: theme.stroke
                    }
                }
            }
        }
        Rectangle {
            visible: !hud.compactTapes && Number.isFinite(strip.trend)
            height: visible ? Math.min(71, Math.abs(strip.trend)*30/strip.spacing) : 0
            width: 3
            color: theme.accent
            x: strip.leftSide ? 112 : 1
            y: strip.trend>0 ? 83-height : 83
        }
        Rectangle {
            y: 64
            width: parent.width
            height: 38
            radius: 5
            color: "#ad072237"
            Text {
                anchors.centerIn: parent
                font.family: theme.digits
                font.pixelSize: 22
                font.bold: true
                color: theme.ink
                text: hud.num(strip.value)
            }
            Text {
                color: theme.accent
                anchors.verticalCenter: parent.verticalCenter
                x: strip.leftSide ? 101 : 4
                text: strip.leftSide ? "▶" : "◀"
            }
        }
        Column {
            y: hud.compactTapes ? 106 : 157
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 3
            Repeater {
                model: strip.leftSide ? ["GS  m/s","VS  "+hud.num(hud.vs),
                          hud.fresh && Number.isFinite(hud.vehicle.airSpeed.rawValue) ? "AS  "+hud.num(hud.vehicle.airSpeed.rawValue) : ""]
                      : ["REL  m","AMSL "+hud.num(hud.altitude),"AGL  "+hud.num(hud.fresh ? hud.externalAgl : NaN)]
                delegate: Text {
                    required property int index
                    required property string modelData
                    anchors.horizontalCenter: parent.horizontalCenter
                    color: index ? theme.ink : theme.accent
                    font.family: theme.digits
                    font.pixelSize: 13
                    font.bold: true
                    style: Text.Outline
                    styleColor: theme.stroke
                    text: modelData
                }
            }
        }
    }
    Strip { leftSide: true }
    Strip { leftSide: false }
    Rectangle {
        id: footer
        anchors.bottom: parent.bottom
        width: parent.width
        height: 38
        color: "#a2082234"
        readonly property int valueSize: hud.width > 1350 ? 13 : 12
        // Keep the delegates in place as telemetry updates.
        readonly property var values: ({
            LAT: hud.num(hud.frame.lat, 6),
            LON: hud.num(hud.frame.lon, 6),
            ALT: hud.num(hud.altitude) + " m",
            DIST: hud.num(hud.fresh ? hud.vehicle.flightDistance.rawValue : NaN, 0) + " m",
            HOME: hud.num(hud.fresh ? hud.vehicle.distanceToHome.rawValue : NaN, 0) + " m",
            TIME: hud.live && hud.bridge ? hud.bridge.flightTimeText || "—" : "—",
            MAG: hud.frame.mag || "—",
            RATE: hud.num(hud.frame.rate) + " Hz",
            DATA: hud.recorded ? hud.frame.source : SimpleTest.saveFlag ? "REC" : "IDLE"
        })
        readonly property color statusColor: hud.recorded ? "#ffda9f" :
                                              SimpleTest.saveFlag ? "#ffa699" : theme.muted
        RowLayout {
            anchors.fill: parent
            anchors.margins: 5
            spacing: 6
            Repeater {
                model: ["LAT", "LON", "ALT", "DIST", "HOME", "TIME", "MAG", "RATE", "DATA"]
                delegate: Item {
                    id: field
                    required property string modelData
                    required property int index
                    Layout.fillWidth: true
                    implicitWidth: pair.implicitWidth
                    implicitHeight: pair.implicitHeight
                    visible: hud.width>=1230 || ![3,4,5].includes(index) && (hud.width>=850 || ![2,7].includes(index))
                    Row {
                        id: pair
                        anchors.centerIn: parent
                        spacing: hud.width < 850 ? 4 : 6
                        Text {
                            anchors.baseline: reading.baseline
                            text: field.modelData
                            color: "#a7cbd9"
                            font.family: theme.digits
                            font.pixelSize: footer.valueSize - 1
                            font.letterSpacing: 0.5
                            font.weight: Font.Medium
                        }
                        Text {
                            id: reading
                            text: footer.values[field.modelData] ?? "—"
                            color: field.modelData === "DATA" ? footer.statusColor :
                                   field.modelData === "MAG" || field.modelData === "RATE" ? "#95e5dc" : "#e5f3f8"
                            font.family: theme.digits
                            font.pixelSize: footer.valueSize
                            font.weight: Font.Medium
                            font.features: { "tnum": 1 }
                        }
                    }
                }
            }
        }
    }
}
