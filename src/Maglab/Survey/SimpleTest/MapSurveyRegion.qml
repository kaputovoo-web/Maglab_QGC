pragma ComponentBehavior: Bound

import QtQuick
import QtPositioning

// Unit-square coordinates match the magnetic raster. Only the raster receives
// gestures: its labels and colour bar are outside this item.
MouseArea {
    id: region
    required property var bounds
    preventStealing: true
    cursorShape: Qt.CrossCursor
    property point center: Qt.point(0.5, 0.5)
    property size extent: Qt.size(0, 0)
    property real angle: 0
    property string gesture: ""
    property point origin
    property point previous
    property real startAngle
    readonly property bool selected: extent.width > 0 && extent.height > 0
    readonly property var coordinate: geo(center)
    readonly property var vertices: {
        if (!selected) return []
        const pts = []
        for (const sign of [[-1,-1],[1,-1],[1,1],[-1,1]]) {
            const d = rotated(sign[0] * extent.width / 2, sign[1] * extent.height / 2, angle)
            const x = center.x + d.x, y = center.y + d.y
            if (x < -1e-9 || y < -1e-9 || x > 1 + 1e-9 || y > 1 + 1e-9) return []
            const v = geo(Qt.point(x, y))
            if (!v.isValid) return []
            pts.push(v)
        }
        return pts
    }
    readonly property real widthMeters: vertices.length ? vertices[0].distanceTo(vertices[1]) : 0
    readonly property real heightMeters: vertices.length ? vertices[1].distanceTo(vertices[2]) : 0
    readonly property bool valid: widthMeters >= 1 && heightMeters >= 1 && coordinate.isValid

    function geo(point) {
        if (!bounds || bounds.minLon === undefined) return QtPositioning.coordinate()
        return QtPositioning.coordinate(bounds.maxLat - point.y * (bounds.maxLat - bounds.minLat),
                                        bounds.minLon + point.x * (bounds.maxLon - bounds.minLon))
    }
    function rotated(x, y, radians) {
        const c = Math.cos(radians), s = Math.sin(radians)
        return Qt.point(c * x - s * y, s * x + c * y)
    }
    function reset() {
        gesture = ""
        angle = 0
        extent = Qt.size(0, 0)
    }
    function begin(x, y) {
        previous = center
        origin = Qt.point(x, y)
        const dx = x - center.x, dy = y - center.y
        const local = rotated(dx, dy, -angle)
        const hw = extent.width / 2, hh = extent.height / 2
        const hit = 10 / width
        if (selected && Math.abs(local.x) < hit && Math.abs(local.y + hh + box.arm / width) < hit) {
            gesture = "rotate"
            startAngle = angle - Math.atan2(dy, dx)
        } else if (selected && Math.abs(Math.abs(local.x) - hw) < Math.min(hit, hw * .65) &&
                   Math.abs(Math.abs(local.y) - hh) < Math.min(hit, hh * .65)) {
            gesture = "resize"
        } else if (selected && Math.abs(local.x) <= hw && Math.abs(local.y) <= hh) {
            gesture = "move"
        } else {
            reset()
            gesture = "draw"
            center = origin
        }
    }
    function adjust(x, y) {
        if (gesture === "rotate") {
            angle = startAngle + Math.atan2(y - center.y, x - center.x)
        } else if (gesture === "resize") {
            const d = rotated(x - center.x, y - center.y, -angle)
            extent = Qt.size(2 * Math.abs(d.x), 2 * Math.abs(d.y))
        } else if (gesture === "move") {
            center = Qt.point(previous.x + x - origin.x, previous.y + y - origin.y)
        } else if (gesture === "draw") {
            center = Qt.point((x + origin.x) / 2, (y + origin.y) / 2)
            extent = Qt.size(Math.abs(x - origin.x), Math.abs(y - origin.y))
        }
    }
    function finish(x, y) {
        adjust(x, y)
        if (gesture === "draw" && Math.max(extent.width, extent.height) * width < 4) {
            // Point selection starts with the photo planner's 20 m footprint.
            const east = geo(Qt.point(0, y)).distanceTo(geo(Qt.point(1, y)))
            const north = geo(Qt.point(x, 0)).distanceTo(geo(Qt.point(x, 1)))
            center = origin
            extent = Qt.size(Math.min(.8, 20 / east), Math.min(.8, 20 / north))
        }
        gesture = ""
    }
    function unit(v) { return Math.max(0, Math.min(1, v)) }
    onPressed: mouse => begin(mouse.x / width, mouse.y / height)
    onPositionChanged: mouse => adjust(unit(mouse.x / width), unit(mouse.y / height))
    onReleased: mouse => finish(unit(mouse.x / width), unit(mouse.y / height))
    onCanceled: reset()

    clip: true
    Rectangle {
        id: box
        visible: region.selected
        width: region.width * region.extent.width
        height: region.height * region.extent.height
        x: region.width * region.center.x - width / 2
        y: region.height * region.center.y - height / 2
        rotation: region.angle * 180 / Math.PI
        color: "#24073550"
        border.color: region.valid ? "#063C56" : "#C13846"
        border.width: 2
        readonly property real arm: 24
        Rectangle { anchors.fill: parent; anchors.margins: 2; border.color: "white"; color: "transparent" }
        Rectangle { anchors.centerIn: parent; width: 9; height: 9; radius: 5; color: "#F15D48"; border.color: "white" }
        Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 2; height: box.arm; y: -height; color: box.border.color }
        Repeater {
            model: 5
            Rectangle {
                required property int index
                width: index === 4 ? 13 : 10
                height: width
                radius: index === 4 ? 7 : 2
                x: (index === 4 ? box.width / 2 : (index % 2) * box.width) - width / 2
                y: (index === 4 ? -box.arm : index < 2 ? 0 : box.height) - height / 2
                color: "white"
                border.color: box.border.color
                border.width: 1.5
            }
        }
    }
}
