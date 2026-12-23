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
    onPitchChanged: horizon.requestPaint()
    onRollChanged: horizon.requestPaint()
    onHeadingChanged: tape.requestPaint()
    onBearingChanged: tape.requestPaint()
    onHomeChanged: tape.requestPaint()

    Canvas {
        id: horizon
        visible: !hud.frame.reviewOpen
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
    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.max(52,hud.bridge ? hud.bridge.toolbarInset + 3 : 52)
        width: Math.min(parent.width*.46,570)
        height: 42
        radius: theme.radius
        color: theme.base
        Canvas {
            id: tape
            anchors.fill: parent
            onPaint: {
                const c = getContext("2d"), h = hud.heading, mid=width/2
                c.clearRect(0,0,width,height)
                c.textAlign="center"
                c.fillStyle="#ebfaff"
                c.font="bold 11px sans-serif"
                if (Number.isFinite(h)) {
                    for (let a=Math.floor((h-50)/5)*5; a<h+50; a+=5) {
                        const x=mid+(a-h)*width/98, v=hud.wrap(a)
                        if (Math.abs(mid-x)<33) continue
                        hud.line(c,x,39,x,v%10?34:28,"#d8f5ff",1)
                        if (v%45===0) c.fillText(["N","NE","E","SE","S","SW","W","NW"][v/45],x,19)
                        else if (v%30===0) c.fillText(v,x,19)
                    }
                    for (const a of [hud.home,hud.bearing]) {
                        if (!Number.isFinite(a)) continue
                        const x=mid+(hud.wrap(a-h+180)-180)*width/98
                        c.fillStyle=a===hud.home?"#ffb340":"#42e8d1"
                        c.fillText(a===hud.home?"H":"▼",Math.min(width-7,Math.max(7,x)),10)
                    }
                }
                c.fillStyle="#42e8d1"
                c.font="bold 19px sans-serif"
                c.fillText(Number.isFinite(h) ? String(hud.wrap(Math.round(h))).padStart(3,"0")+"°" : "—",mid,28)
                hud.line(c,mid,34,mid,42,"#42e8d1",2)
            }
        }
    }
    component Strip: Item {
        id: strip
        required property bool leftSide
        readonly property real value: leftSide ? hud.speed : hud.relative
        readonly property real spacing: leftSide ? 1 : 5
        property real trend: 0
        property real previous: NaN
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
    Strip { leftSide: true; visible: !hud.frame.reviewOpen }
    Strip { leftSide: false; visible: !hud.frame.panelOpen }
    Rectangle {
        anchors.bottom: parent.bottom
        width: parent.width
        height: 38
        color: "#a2082234"
        RowLayout {
            anchors.fill: parent
            anchors.margins: 5
            spacing: 6
            Repeater {
                model: [
                    ["LAT",hud.num(hud.frame.lat,6)],["LON",hud.num(hud.frame.lon,6)],
                    ["ALT",hud.num(hud.altitude)+" m"],
                    ["DIST",hud.num(hud.fresh?hud.vehicle.flightDistance.rawValue:NaN,0)+" m"],
                    ["HOME",hud.num(hud.fresh?hud.vehicle.distanceToHome.rawValue:NaN,0)+" m"],
                    ["TIME",hud.live && hud.bridge ? hud.bridge.flightTimeText || "—" : "—"],
                    ["MAG",hud.frame.mag || "—"],["RATE",hud.num(hud.frame.rate)+" Hz"],
                    ["DATA",hud.recorded ? hud.frame.source : SimpleTest.saveFlag ? "REC" : "IDLE"]
                ]
                delegate: Text {
                    required property var modelData
                    required property int index
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    visible: hud.width>=1230 || ![3,4,5].includes(index) && (hud.width>=850 || ![2,7].includes(index))
                    font.family: theme.digits
                    font.pixelSize: hud.width>1350 ? 13 : 12
                    font.weight: Font.Medium
                    text: modelData[0]+" "+modelData[1]
                    color: index>=6 ? theme.accent : theme.ink
                }
            }
        }
    }
}
