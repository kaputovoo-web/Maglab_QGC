import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

Button {
    id:             control
    padding:        ScreenTools.defaultFontPixelWidth * 0.75
    leftPadding:    ScreenTools.defaultFontPixelWidth * 1.3
    implicitHeight: Math.max(38, ScreenTools.defaultFontPixelHeight * 2.2)
    hoverEnabled:   !ScreenTools.isMobile
    autoExclusive:  true
    property bool instantSelection: false
    icon.color:     textColor

    property color _accent:       "#008C9E"
    property color _accentSoft:   "#E7F6F8"
    property color _hoverSurface: "#F1F5F9"
    property color _textColor:    "#263445"
    property color textColor: checked || pressed ? _accent : _textColor
    property bool expandable: false
    property bool expanded:   false

    signal toggleExpand()

    QGCPalette {
        id:                 qgcPal
        colorGroupEnabled:  control.enabled
    }

    background: Rectangle {
        color:      checked || pressed ? _accentSoft : (enabled && hovered ? _hoverSurface : "transparent")
        radius:     10
        Behavior on color { enabled: !control.instantSelection; ColorAnimation { duration: 140 } }
        Rectangle {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            width: 3
            height: control.checked || control.pressed ? parent.height * 0.55 : 0
            radius: 2
            color: control._accent
            Behavior on height { enabled: !control.instantSelection; NumberAnimation { duration: 140 } }
        }
    }

    contentItem: RowLayout {
        spacing: ScreenTools.defaultFontPixelWidth

        QGCColoredImage {
            source: control.icon.source
            color:  control.icon.color
            Layout.preferredWidth: ScreenTools.defaultFontPixelHeight
            Layout.preferredHeight: Layout.preferredWidth
        }

        QGCLabel {
            id:                     displayText
            Layout.fillWidth:       true
            text:                   control.text
            elide:                  Text.ElideRight
            ToolTip.visible:        truncated && control.hovered
            ToolTip.text:           text
            color:                  control.textColor
            font.weight:            control.checked || control.pressed ? 650 : 400
            horizontalAlignment:    QGCLabel.AlignLeft
        }

        QGCColoredImage {
            visible:    control.expandable
            source:     "/InstrumentValueIcons/cheveron-right.svg"
            color:      control.textColor
            Layout.preferredWidth: ScreenTools.defaultFontPixelHeight * 0.7
            Layout.preferredHeight: Layout.preferredWidth
            Behavior on rotation { enabled: !control.instantSelection; NumberAnimation { duration: 130 } }
            rotation:   control.expanded ? 90 : 0

            MouseArea {
                anchors.fill: parent
                anchors.margins: -ScreenTools.defaultFontPixelWidth
                onClicked: control.toggleExpand()
            }
        }
    }
}
