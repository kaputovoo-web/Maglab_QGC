import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QGroundControl
import QGroundControl.Controls

// Local presentation controls for the white MagLab panel. Leave the global
// flight palette alone, including when the application uses dark mode.
QtObject {
    component Action: Button {
        id: control
        property bool primary: false
        property bool danger: false
        property bool flatStyle: false
        implicitHeight: ScreenTools.isMobile ? 40 : 34
        horizontalPadding: 13
        hoverEnabled: true
        font.pixelSize: Math.max(14, ScreenTools.defaultFontPixelHeight * 0.82)
        font.weight: primary ? Font.DemiBold : Font.Medium
        background: Rectangle {
            radius: 7
            color: !control.enabled ? "#F2F5F8" : control.danger ? "#C83D50"
                   : control.primary ? (control.down ? "#055F62" : control.hovered ? "#078D8B" : "#087B7B")
                   : control.down ? "#D8EFEE" : control.hovered ? "#EBF7F6" : "#FFFFFF"
            border.width: control.visualFocus ? 2 : (control.primary || control.flatStyle || control.danger ? 0 : 1)
            border.color: control.visualFocus ? "#459FD4" : "#D7E2E9"
        }
        contentItem: Text {
            text: control.text
            font: control.font
            color: !control.enabled ? "#8293A3" : (control.primary || control.danger ? "white" : "#29445C")
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
    }

    component TrashButton: Button {
        id: trash
        implicitWidth: ScreenTools.isMobile ? 42 : 34
        implicitHeight: implicitWidth
        padding: 6
        hoverEnabled: true
        display: AbstractButton.IconOnly
        icon.source: "qrc:/res/TrashCan.svg"
        icon.width: 19
        icon.height: 19
        icon.color: !enabled ? "#ABBAC4" : down ? "#A7321F" : "#D45937"
        Accessible.name: qsTr("移至回收站")
        ToolTip.visible: hovered && !pressed
        ToolTip.delay: 500
        ToolTip.text: Accessible.name
        background: Rectangle {
            radius: 8
            color: trash.down ? "#FADACE" : trash.hovered || trash.visualFocus ? "#FFF0EA" : "transparent"
            border.width: trash.visualFocus ? 1 : 0
            border.color: "#E47854"
        }
    }

    component Field: QGCTextField {
        id: field
        implicitHeight: ScreenTools.isMobile ? 40 : 34
        font.pointSize: Math.max(11, ScreenTools.defaultFontPointSize)
        color: "#18344D"
        background: Rectangle {
            radius: 6
            color: "#F7FAFC"
            border.color: field.validationError ? "#C83D50" : field.activeFocus ? "#087B7B" : "#DCE5ED"
        }
    }

    component Choice: ComboBox {
        id: choice
        implicitWidth: 145
        implicitHeight: ScreenTools.isMobile ? 40 : 34
        leftPadding: 11
        rightPadding: 26
        font.pixelSize: 14
        palette.text: "#18344D"
        palette.buttonText: "#18344D"
        palette.windowText: "#18344D"
        palette.window: "white"
        palette.base: "white"
        palette.highlight: "#D9F1EF"
        palette.highlightedText: "#075C62"
        background: Rectangle {
            radius: 6
            color: "#F7FAFC"
            border.color: choice.activeFocus ? "#087B7B" : "#DCE5ED"
        }
        contentItem: Text {
            text: choice.displayText
            font: choice.font
            verticalAlignment: Text.AlignVCenter
            color: "#18344D"
            elide: Text.ElideMiddle
        }
        indicator: Text {
            x: choice.width - width - 11
            anchors.verticalCenter: parent.verticalCenter
            text: "⌄"
            color: "#49667D"
            font.pixelSize: 16
        }
        delegate: ItemDelegate {
            required property int index
            width: choice.width
            text: choice.textAt(index)
            highlighted: choice.highlightedIndex === index
            contentItem: Text {
                text: parent.text
                elide: Text.ElideMiddle
                color: "#18344D"
                font: choice.font
            }
            background: Rectangle { color: parent.highlighted ? "#E1F3F2" : "#FFFFFF" }
        }
    }

    component Check: QGCCheckBox {
        textColor: "#28465C"
        textFontPointSize: Math.max(11, ScreenTools.defaultFontPointSize)
    }

    component Toggle: Switch {
        id: toggle
        padding: 2
        implicitWidth: 44
        implicitHeight: ScreenTools.isMobile ? 40 : 32
        indicator: Rectangle {
            implicitWidth: 38
            implicitHeight: 22
            anchors.centerIn: parent
            radius: 11
            color: toggle.checked ? "#087B7B" : "#B5C4D1"
            border.width: toggle.visualFocus ? 2 : 0
            border.color: "#459FD4"
            Rectangle {
                width: 16
                height: 16
                radius: 8
                x: toggle.checked ? 19 : 3
                y: 3
                color: "white"
                Behavior on x { NumberAnimation { duration: 90 } }
            }
        }
    }

    component Card: Rectangle {
        id: card
        default property alias content: stack.data
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignTop
        implicitHeight: stack.implicitHeight + 32
        radius: 12
        color: "#FFFFFF"
        border.color: "#DCE6EE"
        ColumnLayout {
            id: stack
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 16
            spacing: 12
        }
    }

    component SectionLabel: Text {
        font.family: ScreenTools.normalFontFamily
        font.pixelSize: 16
        font.weight: Font.DemiBold
        color: "#102A43"
    }

    component FieldLabel: Text {
        font.family: ScreenTools.normalFontFamily
        font.pixelSize: 13
        color: "#536D82"
    }

    component Heading: SectionLabel {
        Layout.fillWidth: true
        elide: Text.ElideRight
    }

    component Caption: FieldLabel {}

    component Readout: ColumnLayout {
        id: readout
        property string label
        property string value
        property color tone: "#173952"
        Layout.fillWidth: true
        Layout.preferredWidth: 140
        spacing: 5
        Text { text: readout.label; color: "#587185"; font.pixelSize: 13 }
        Text {
            Layout.fillWidth: true
            text: readout.value
            color: readout.tone
            font.pixelSize: 18
            font.weight: Font.DemiBold
            elide: Text.ElideMiddle
        }
    }
}
