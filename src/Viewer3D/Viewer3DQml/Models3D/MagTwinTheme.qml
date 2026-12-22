import QtQuick

QtObject {
    readonly property color ink: "#f2f8fc"
    readonly property color muted: "#b9d5df"
    readonly property color accent: "#42e8d1"
    readonly property color amber: "#ffb340"
    readonly property color base: "#99092234"
    readonly property color clear: "#00071923"
    readonly property color stroke: "#8906141e"
    readonly property int radius: 8
    readonly property int padding: 10
    readonly property int duration: 150
    readonly property string digits: Qt.platform.os === "osx" ? "Helvetica Neue" : Qt.application.font.family
    function number(v, places) {
        if (!Number.isFinite(v)) return "—"
        const value = Math.abs(v) < 0.5 * Math.pow(10, -places) ? 0 : v
        return value.toFixed(places)
    }
}
