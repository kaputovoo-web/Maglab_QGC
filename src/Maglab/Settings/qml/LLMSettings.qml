/****************************************************************************
 *
 * (c) 2009-2020 QGROUNDCONTROL PROJECT <http://www.qgroundcontrol.org>
 *
 * QGroundControl is licensed according to the terms in the file
 * COPYING.md in the root of the source code directory.
 *
 ****************************************************************************/

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import QGC as Backend
import QGroundControl
import QGroundControl.Controls
import QGroundControl.FactControls

ColumnLayout {
    id: root
    spacing: 14
    Backend.LLMSettings { id: settings }

    component Input: FactTextField {
        id: input
        Layout.fillWidth: true
        Layout.minimumWidth: 60
        Layout.preferredWidth: 240
        implicitHeight: ScreenTools.isMobile ? 40 : 34
        font.pointSize: Math.max(11, ScreenTools.defaultFontPointSize)
        showUnits: false
        Component.onCompleted: cursorPosition = 0
        onUpdated: cursorPosition = 0
        ToolTip.visible: hovered && !activeFocus && echoMode === TextInput.Normal
                         && contentWidth > width - leftPadding - rightPadding
        ToolTip.text: echoMode === TextInput.Normal ? text : ""
        ToolTip.delay: 500
        color: "#18344D"
        background: Rectangle {
            radius: 6
            color: "#F7FAFC"
            border.color: input.validationError ? "#C83D50" : input.activeFocus ? "#087B7B" : "#DCE5ED"
        }
    }

    component ServiceFields: ColumnLayout {
        id: service
        required property string title
        required property Backend.Fact endpoint
        required property Backend.Fact modelName
        required property Backend.Fact apiKey
        Layout.fillWidth: true
        spacing: 12

        MagUi.Heading { text: service.title }
        GridLayout {
            Layout.fillWidth: true
            columns: 2
            columnSpacing: 14
            rowSpacing: 10
            MagUi.Caption { text: qsTr("接口地址") }
            Input { fact: service.endpoint }
            MagUi.Caption { text: qsTr("模型") }
            Input { fact: service.modelName }
            MagUi.Caption { text: qsTr("密钥") }
            Input {
                fact: service.apiKey
                echoMode: TextInput.Password
                inputMethodHints: Qt.ImhHiddenText | Qt.ImhNoPredictiveText | Qt.ImhSensitiveData
            }
        }
    }

    GridLayout {
        Layout.fillWidth: true
        columns: root.width >= 828 ? 2 : 1
        columnSpacing: 14
        rowSpacing: 14
        MagUi.Card {
            Layout.preferredWidth: 520
            ServiceFields {
                title: qsTr("航线模型")
                endpoint: settings.apiEndpoint
                modelName: settings.modelName
                apiKey: settings.apiKey
            }
        }
        MagUi.Card {
            Layout.preferredWidth: 520
            ServiceFields {
                title: qsTr("语音转写")
                endpoint: settings.sttEndpoint
                modelName: settings.sttModel
                apiKey: settings.sttApiKey
            }
        }
    }

    MagUi.Card {
        MagUi.Heading { text: qsTr("规划参数") }
        GridLayout {
            Layout.fillWidth: true
            columns: root.width >= 640 ? 4 : 2
            columnSpacing: 14
            rowSpacing: 10
            MagUi.Caption { text: qsTr("速度 (m/s)") }
            Input { fact: settings.defaultFlightSpeed }
            MagUi.Caption { text: qsTr("高度参考") }
            MagUi.Choice {
                Layout.fillWidth: true
                Layout.preferredWidth: 240
                model: [qsTr("相对起飞点"), qsTr("海拔高度")]
                currentIndex: settings.defaultAltitudeMode.rawValue
                onActivated: index => settings.defaultAltitudeMode.rawValue = index
            }
        }
        MagUi.Caption { text: qsTr("规划提示词") }
        ScrollView {
            Layout.fillWidth: true
            Layout.preferredHeight: 150
            clip: true
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
            background: Rectangle {
                radius: 6
                color: "#F7FAFC"
                border.color: prompt.activeFocus ? "#087B7B" : "#DCE5ED"
            }
            TextArea {
                id: prompt
                padding: 10
                rightPadding: 20
                color: "#18344D"
                selectionColor: "#087B7B"
                font.pixelSize: 14
                background: null
                wrapMode: TextEdit.Wrap
                textFormat: TextEdit.PlainText
                selectByMouse: true
                text: settings.systemPrompt.valueString
                onEditingFinished: {
                    if (text !== settings.systemPrompt.valueString)
                        settings.systemPrompt.value = text
                }
            }
        }
    }
}
