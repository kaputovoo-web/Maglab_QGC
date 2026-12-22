/****************************************************************************
 *
 * (c) 2009-2020 QGROUNDCONTROL PROJECT <http://www.qgroundcontrol.org>
 *
 * QGroundControl is licensed according to the terms in the file
 * COPYING.md in the root of the source code directory.
 *
 ****************************************************************************/

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import QGC as Backend
import QGroundControl
import QGroundControl.FactControls
import QGroundControl.Controls

Rectangle {
    id:             settingsRoot
    color:          qgcPal.window
    anchors.fill:   parent
    anchors.margins: ScreenTools.defaultFontPixelWidth

    Backend.LLMSettings { id: settings }
    QGCPalette { id: qgcPal; colorGroupEnabled: true }

    readonly property var _llmSettings: settings
    readonly property bool _narrow: width < ScreenTools.defaultFontPixelWidth * 65
    property real   _labelWidth:    _narrow ? 0 : ScreenTools.defaultFontPixelWidth * 18
    property real   _margins:       ScreenTools.defaultFontPixelWidth

    Flickable {
        anchors.fill:   parent
        clip:           true
        contentHeight:  column.height + (_margins * 2)
        boundsBehavior: Flickable.StopAtBounds

        ColumnLayout {
            id:         column
            spacing:    ScreenTools.defaultFontPixelHeight * 0.8
            width:      settingsRoot.width

            // ---- LLM API Section -------------------------------------------
            QGCLabel {
                text:           qsTr("航线模型")
                font.pointSize: ScreenTools.largeFontPointSize
            }
            Rectangle {
                Layout.fillWidth:   true
                implicitHeight:     llmApiGrid.implicitHeight + (settingsRoot._margins * 2)
                color:              qgcPal.windowShade
                radius:             10

                GridLayout {
                    id:             llmApiGrid
                    width:          parent.width - _margins * 2
                    anchors.left:   parent.left
                    anchors.top:    parent.top
                    anchors.margins: _margins
                    columns:        settingsRoot._narrow ? 1 : 2
                    columnSpacing:  _margins
                    rowSpacing:     ScreenTools.defaultFontPixelHeight

                    QGCLabel {
                        text:               qsTr("接口地址")
                        Layout.minimumWidth: _labelWidth
                    }
                    FactTextField {
                        Layout.fillWidth:   true
                        fact:               _llmSettings.apiEndpoint
                    }
                    QGCLabel {
                        text:               qsTr("模型")
                        Layout.minimumWidth: _labelWidth
                    }
                    FactTextField {
                        Layout.fillWidth:   true
                        fact:               _llmSettings.modelName
                    }
                    QGCLabel {
                        text:               qsTr("密钥")
                        Layout.minimumWidth: _labelWidth
                    }
                    FactTextField {
                        Layout.fillWidth:   true
                        fact:               _llmSettings.apiKey
                        echoMode:           TextInput.Password
                    }
                    QGCLabel {
                        text:               qsTr("默认速度")
                        Layout.minimumWidth: _labelWidth
                    }
                    FactTextField {
                        Layout.fillWidth:   true
                        fact:               _llmSettings.defaultFlightSpeed
                    }
                    QGCLabel {
                        text:               qsTr("高度参考")
                        Layout.minimumWidth: _labelWidth
                    }
                    FactComboBox {
                        Layout.fillWidth:   true
                        fact:               _llmSettings.defaultAltitudeMode
                    }
                }
            }

            // ---- STT Section -----------------------------------------------
            QGCLabel {
                text:           qsTr("语音转写")
                font.pointSize: ScreenTools.largeFontPointSize
            }
            Rectangle {
                Layout.fillWidth:   true
                implicitHeight:     sttGrid.implicitHeight + (settingsRoot._margins * 2)
                color:              qgcPal.windowShade
                radius:             10

                GridLayout {
                    id:             sttGrid
                    width:          parent.width - _margins * 2
                    anchors.left:   parent.left
                    anchors.top:    parent.top
                    anchors.margins: _margins
                    columns:        settingsRoot._narrow ? 1 : 2
                    columnSpacing:  _margins
                    rowSpacing:     ScreenTools.defaultFontPixelHeight

                    QGCLabel {
                        text:               qsTr("接口地址")
                        Layout.minimumWidth: _labelWidth
                    }
                    FactTextField {
                        Layout.fillWidth:   true
                        fact:               _llmSettings.sttEndpoint
                    }
                    QGCLabel {
                        text:               qsTr("模型")
                        Layout.minimumWidth: _labelWidth
                    }
                    FactTextField {
                        Layout.fillWidth:   true
                        fact:               _llmSettings.sttModel
                    }
                    QGCLabel {
                        text:               qsTr("密钥")
                        Layout.minimumWidth: _labelWidth
                    }
                    FactTextField {
                        Layout.fillWidth:   true
                        fact:               _llmSettings.sttApiKey
                        echoMode:           TextInput.Password
                    }
                }
            }

            // ---- System Prompt Section -------------------------------------
            QGCLabel {
                text:           qsTr("规划规则")
                font.pointSize: ScreenTools.largeFontPointSize
            }
            Rectangle {
                Layout.fillWidth:   true
                implicitHeight:     promptGrid.implicitHeight + (settingsRoot._margins * 2)
                color:              qgcPal.windowShade
                radius:             10

                GridLayout {
                    id:             promptGrid
                    width:          parent.width - _margins * 2
                    anchors.left:   parent.left
                    anchors.top:    parent.top
                    anchors.margins: _margins
                    columns:        settingsRoot._narrow ? 1 : 2
                    columnSpacing:  _margins
                    rowSpacing:     ScreenTools.defaultFontPixelHeight

                    QGCLabel {
                        text:               qsTr("提示词")
                        Layout.minimumWidth: _labelWidth
                    }
                    FactTextField {
                        Layout.fillWidth:   true
                        Layout.minimumHeight: ScreenTools.defaultFontPixelHeight * 6
                        fact:               _llmSettings.systemPrompt
                    }
                }
            }

            // Spacer at bottom
            Item { Layout.fillHeight: true }
        }
    }
}
