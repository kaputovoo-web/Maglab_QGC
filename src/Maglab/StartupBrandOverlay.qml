import QtQuick
import QGroundControl

// Static vector traces are painted once. Only the small sweep and the final fade animate.
Item {
    id: root
    anchors.fill: parent
    z: QGroundControl.zOrderTopMost + 50
    readonly property real scaleUnit: Math.max(0.38, Math.min(1.28, width / 1060, height / 660))

    Loader {
        id: artwork
        anchors.fill: parent
        sourceComponent: Item {
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position: 0; color: "#FCFEFF" }
                    GradientStop { position: 0.54; color: "#F6FBFC" }
                    GradientStop { position: 1; color: "#E5F3F5" }
                }
            }
            Canvas {
                id: survey
                width: parent.width
                height: parent.height * 0.55
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: parent.height * 0.055
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()
                onPaint: {
                    const c = getContext("2d")
                    c.clearRect(0, 0, width, height)
                    for (let row = 0; row < 24; ++row) {
                        const k = row / 23
                        c.beginPath()
                        for (let i = 0; i <= 180; ++i) {
                            const x = i / 180
                            const left = Math.exp(-Math.pow((x - 0.105 - k * 0.055) / 0.119, 2))
                            const right = Math.exp(-Math.pow((x - 0.885 - k * 0.067) / 0.133, 2))
                            const y = 0.66 + 0.155 * k - (0.37 - 0.32 * k) * left - (0.49 - 0.41 * k) * right
                                      + 0.043 * Math.sin(18 * x - 2.5 * k)
                            if (i === 0) c.moveTo(x * width, y * height)
                            else c.lineTo(x * width, y * height)
                        }
                        c.strokeStyle = row % 6 === 0 ? "#55039196" : "#260786A0"
                        c.lineWidth = row % 6 === 0 ? 1.25 : 0.85
                        c.stroke()
                    }
                }
            }
            Item {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: -parent.height * 0.103
                width: 500
                height: 170
                scale: root.scaleUnit
                Column {
                    anchors.centerIn: parent
                    spacing: 14
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: 0
                        Text { text: "Mag"; color: "#10324A"; font.pixelSize: 72; font.weight: Font.Bold; font.letterSpacing: -2 }
                        Text { text: "Lab"; color: "#007F81"; font.pixelSize: 72; font.weight: Font.DemiBold; font.letterSpacing: -2 }
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: qsTr("无人机航磁测量系统")
                        font.pixelSize: 17
                        font.letterSpacing: 7
                        font.weight: Font.Medium
                        color: "#476778"
                    }
                    Item { width: 1; height: 4 }
                    Rectangle {
                        id: track
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 206
                        height: 3
                        radius: 1.5
                        color: "#D5E8EB"
                        clip: true
                        Rectangle {
                            width: 74
                            height: track.height
                            radius: 1.5
                            color: "#099B99"
                            NumberAnimation on x {
                                running: root.visible
                                from: -74
                                to: track.width
                                duration: 1050
                                loops: Animation.Infinite
                                easing.type: Easing.InOutSine
                            }
                        }
                    }
                }
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: parent.height * 0.35
                spacing: 26
                scale: root.scaleUnit
                Image {
                    width: 86
                    height: 70
                    source: "qrc:/maglab/hyh.png"
                    sourceSize.width: 258
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                    mipmap: true
                }
                Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 1; height: 42; color: "#AECAD1" }
                Image {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 214
                    height: 57
                    source: "qrc:/maglab/heu_standard.png"
                    sourceSize.width: 642
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                    mipmap: true
                }
            }
        }
    }
    SequentialAnimation {
        running: true
        PauseAnimation { duration: 4740 }
        NumberAnimation { target: root; property: "opacity"; to: 0; duration: 260; easing.type: Easing.InOutQuad }
        ScriptAction { script: { root.visible = false; artwork.active = false } }
    }
}
