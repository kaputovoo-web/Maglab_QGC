import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls
import QGroundControl.FactControls

Rectangle {
    id: planner
    required property var missionItem
    required property real availableWidth
    height: visible ? mainColumn.implicitHeight + _margin * 2 : 0
    width: availableWidth
    color: qgcPal.windowShade
    radius: _radius

    readonly property real _margin: Math.max(7, ScreenTools.defaultFontPixelWidth * 0.75)
    readonly property real _cardPad: Math.max(10, ScreenTools.defaultFontPixelWidth)
    readonly property real _radius: Math.max(7, ScreenTools.defaultFontPixelWidth * 0.75)
    readonly property bool _narrow: width < 340
    readonly property int _modeColumns: width >= Math.max(315, ScreenTools.defaultFontPixelHeight * 17) ? 4 : 2
    property string draftMode: ""
    property var draft: ({})
    property string draftError: ""
    readonly property var fieldNames: ({
        spacing: "间距 m", turns: "圈数", altitude: "高度 m", startRadius: "首圈半径 m",
        angle: "角度 °", width: "宽度 m", height: "长度 m", rotationAngle: "旋转 °",
        maxBankAngle: "坡度 °", flightSpeed: "速度 m/s", legs: "边数"
    })

    function discard() {
        draftMode = ""
        draftError = ""
        draft = ({})
        if (missionItem) missionItem.cancelVoiceInput()
    }
    onVisibleChanged: if (!visible && missionItem && missionItem.planMode === 0) discard()
    Connections {
        target: Qt.application
        function onStateChanged() {
            if (Qt.application.state !== Qt.ApplicationActive && mic.pressed) planner.discard()
        }
    }
    Component.onDestruction: if (missionItem && missionItem.planMode === 0) missionItem.cancelVoiceInput()
    property real _spiralFirstArcRadius: missionItem.spiralFirstArcRadius
    property real _spiralSuggestedMaxSpeed: missionItem.spiralSafeEntrySpeed
    property bool _spiralSpeedWarning: missionItem.spiralEntrySpeedLimited
    QGCPalette { id: qgcPal; colorGroupEnabled: true }

    // ---------------- shared building blocks ----------------
    component PlanButton: QGCButton {
        backRadius: 7
        leftPadding: 6
        rightPadding: 6
        showBorder: false
        backgroundColor: primary && enabled ? "#007980" : qgcPal.windowShadeDark
        textColor: !enabled ? qgcPal.colorGrey : primary ? "white" : qgcPal.text
    }

    component Card: Rectangle {
        id: card
        default property alias content: cardColumn.data
        Layout.fillWidth: true
        implicitHeight: cardColumn.implicitHeight + _cardPad * 2
        color: qgcPal.window
        radius: planner._radius
        border.width: 1
        border.color: qgcPal.windowShade
        ColumnLayout {
            id: cardColumn
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: planner._cardPad
            spacing: planner._margin
        }
    }

    component SectionTitle: RowLayout {
        property string title
        Layout.fillWidth: true
        spacing: planner._margin
        Rectangle {
            Layout.preferredWidth: ScreenTools.defaultFontPixelWidth * 0.4
            Layout.preferredHeight: ScreenTools.defaultFontPixelHeight * 1.1
            radius: width / 2
            color: "#00999f"
        }
        QGCLabel {
            Layout.fillWidth: true
            text: title
            font.bold: true
            elide: Text.ElideRight
        }
    }

    component ParamSlider: QGCSlider {
        id: slider
        property var fact
        property real step: 1
        from: fact ? fact.min : 0
        to: fact ? fact.max : 1
        stepSize: step
        Layout.preferredHeight: implicitHeight
        Binding {
            target: slider
            property: "value"
            value: slider.fact ? slider.fact.value : 0
            when: !slider.pressed
            restoreMode: Binding.RestoreBindingOrValue
        }
        onMoved: if (fact) fact.value = value
    }

    component ParamRow: ColumnLayout {
        id: paramRow
        property string label
        property var fact
        property real step: 1
        property string unit: fact ? fact.units : ""
        Layout.fillWidth: true
        spacing: 2
        RowLayout {
            Layout.fillWidth: true
            spacing: planner._margin
            QGCLabel {
                Layout.fillWidth: planner._narrow
                Layout.preferredWidth: planner._narrow ? 0 : Math.max(ScreenTools.defaultFontPixelWidth * 7.5, planner.width * 0.2)
                Layout.maximumWidth: planner._narrow ? planner.width : Number.POSITIVE_INFINITY
                text: paramRow.label
                elide: Text.ElideRight
                font.pointSize: ScreenTools.defaultFontPointSize
            }
            FactTextField {
                Layout.preferredWidth: planner._narrow ? ScreenTools.defaultFontPixelWidth * 9
                                                    : Math.max(58, ScreenTools.defaultFontPixelWidth * 7)
                Layout.maximumWidth: Layout.preferredWidth
                fact: paramRow.fact
                showUnits: false
            }
            QGCLabel {
                Layout.preferredWidth: Math.max(35, ScreenTools.defaultFontPixelWidth * 4.8)
                Layout.maximumWidth: Layout.preferredWidth
                text: paramRow.unit
                elide: Text.ElideRight
                color: qgcPal.colorGrey
                font.pointSize: ScreenTools.defaultFontPointSize
            }
            ParamSlider {
                Layout.fillWidth: true
                visible: !planner._narrow
                fact: paramRow.fact
                step: paramRow.step
            }
        }
        ParamSlider {
            Layout.fillWidth: true
            visible: planner._narrow
            fact: paramRow.fact
            step: paramRow.step
        }
    }

    component AltitudeModeRow: RowLayout {
        property var modeFact
        Layout.fillWidth: true
        spacing: planner._margin
        QGCLabel {
            Layout.preferredWidth: Math.max(ScreenTools.defaultFontPixelWidth * 8, planner.width * 0.22)
            text: qsTr("高度参考")
            font.pointSize: ScreenTools.defaultFontPointSize
        }
        FactComboBox {
            Layout.fillWidth: true
            fact: modeFact
            indexModel: false
        }
    }

    component EnumSelector: RowLayout {
        id: enumRow
        property var fact
        Layout.fillWidth: true
        spacing: planner._margin
        FactComboBox {
            Layout.fillWidth: true
            visible: planner._narrow
            fact: enumRow.fact
            indexModel: false
        }
        Repeater {
            model: planner._narrow ? [] : (fact ? fact.enumStrings : [])
            PlanButton {
                Layout.fillWidth: true
                text: modelData
                primary: fact && fact.enumIndex === index
                onClicked: if (fact) fact.enumIndex = index
            }
        }
    }

    component StatsRow: Flow {
        Layout.fillWidth: true
        spacing: planner._margin * 1.5
        QGCLabel {
            text: qsTr("距离 %1 %2")
                .arg(QGroundControl.unitsConversion.metersToAppSettingsHorizontalDistanceUnits(missionItem.complexDistance).toFixed(0))
                .arg(QGroundControl.unitsConversion.appSettingsHorizontalDistanceUnitsString)
            font.pointSize: ScreenTools.defaultFontPointSize
        }
        QGCLabel {
            text: qsTr("任务项 %1").arg(missionItem.waypointCount)
            font.pointSize: ScreenTools.defaultFontPointSize
        }
        QGCLabel {
            text: {
                const seconds = Math.round(missionItem.estimatedFlightTime)
                if (seconds <= 0) return qsTr("时间 --")
                return qsTr("时间 %1:%2").arg(Math.floor(seconds / 60))
                    .arg((seconds % 60) < 10 ? "0" : "")
                    + (seconds % 60)
            }
            font.pointSize: ScreenTools.defaultFontPointSize
        }
    }

    ColumnLayout {
        id: mainColumn
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: planner._margin
        spacing: planner._margin

        RowLayout {
            Layout.fillWidth: true
            spacing: planner._margin
            Rectangle {
                Layout.preferredWidth: ScreenTools.defaultFontPixelWidth * 0.5
                Layout.preferredHeight: ScreenTools.defaultFontPixelHeight * 1.4
                radius: width / 2
                color: "#00999f"
            }
            QGCLabel {
                Layout.fillWidth: true
                text: qsTr("LLM 航线规划")
                font.bold: true
                font.pointSize: ScreenTools.mediumFontPointSize
                elide: Text.ElideRight
            }
            QGCLabel {
                text: missionItem.readyForSaveState === 0 ? qsTr("就绪") : qsTr("待完善")
                color: missionItem.readyForSaveState === 0 ? "#36ad7d" : qgcPal.colorOrange
                font.pointSize: ScreenTools.defaultFontPointSize
            }
        }

        GridLayout {
            Layout.fillWidth: true
            columns: planner._modeColumns
            columnSpacing: planner._margin * 0.5
            rowSpacing: planner._margin * 0.5
            Repeater {
                model: [{mode: 1, name: qsTr("螺旋")}, {mode: 4, name: qsTr("方形")},
                        {mode: 3, name: qsTr("自定义")}, {mode: 0, name: qsTr("语音") }]
                PlanButton {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    text: modelData.name
                    primary: missionItem.planMode === modelData.mode
                    onClicked: missionItem.planMode = modelData.mode
                }
            }
        }

        Card {
            visible: missionItem.planMode === 0
            RowLayout {
                Layout.fillWidth: true
                spacing: 14
                Item {
                    Layout.preferredWidth: ScreenTools.defaultFontPixelHeight * 3
                    Layout.preferredHeight: Layout.preferredWidth
                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: mic.pressed ? "#e25151" : "#00a3a6"
                        opacity: 0.28
                        SequentialAnimation on scale {
                            running: mic.visible && planner.visible
                            loops: Animation.Infinite
                            NumberAnimation { from: 0.87; to: 1.12; duration: mic.pressed ? 470 : 1300; easing.type: Easing.InOutSine }
                            NumberAnimation { to: 0.87; duration: mic.pressed ? 470 : 1300; easing.type: Easing.InOutSine }
                        }
                    }
                    Rectangle {
                        anchors.centerIn: parent
                        width: parent.width * 0.83
                        height: width
                        radius: width / 2
                        color: mic.pressed ? "#c43845" : "#007f89"
                        QGCColoredImage {
                            anchors.centerIn: parent
                            width: parent.width * 0.55
                            height: width
                            source: "qrc:/maglab/Images/Microphone.svg"
                            color: "white"
                        }
                    }
                    MouseArea {
                        id: mic
                        anchors.fill: parent
                        enabled: !missionItem.offlineVoice || missionItem.offlineVoiceAvailable
                        Accessible.name: qsTr("按住说话")
                        onPressed: { planner.discard(); promptInput.clear(); missionItem.startVoiceRecording() }
                        onReleased: missionItem.stopVoiceRecording()
                        onCanceled: planner.discard()
                    }
                }
                QGCLabel {
                    Layout.fillWidth: true
                    text: mic.pressed ? qsTr("松开转写") : qsTr("按住说话")
                    wrapMode: Text.Wrap
                    font.bold: true
                }
                QGCComboBox {
                    Layout.preferredWidth: 100
                    model: [qsTr("离线"), qsTr("在线")]
                    currentIndex: missionItem.offlineVoice ? 0 : 1
                    enabled: !mic.pressed
                    onActivated: index => { planner.discard(); missionItem.offlineVoice = index === 0 }
                }
            }
            QGCLabel {
                visible: missionItem.offlineVoice && !missionItem.offlineVoiceAvailable
                text: qsTr("未安装语音包 · 可输入文字")
                color: qgcPal.colorOrange
            }
            QGCTextField {
                id: promptInput
                Layout.fillWidth: true
                placeholderText: qsTr("螺旋 5 圈，间距 25 米")
                onTextEdited: planner.discard()
            }
            Connections {
                target: missionItem
                function onVoiceTranscriptReady(text) { promptInput.text = text }
                function onPlanModeChanged() { planner.draftMode = ""; planner.draftError = "" }
                function onDraftReady(mode, parameters) {
                    planner.draft = parameters
                    planner.draftMode = mode
                }
            }
            PlanButton {
                Layout.fillWidth: true
                text: qsTr("预览参数")
                enabled: !mic.pressed && promptInput.text.trim().length > 0
                primary: !draftMode
                onClicked: { planner.discard(); missionItem.sendToLLM(promptInput.text) }
            }
            QGCLabel {
                Layout.fillWidth: true
                visible: text.length > 0
                text: missionItem.voiceStatusText || ""
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
            }
        }

        Card {
            visible: missionItem.planMode === 0 && draftMode !== ""
            SectionTitle {
                title: ({spiral: "螺旋", square: "方形", custom: "自定义", survey: "测区"})[draftMode] || qsTr("未知模式")
            }
            QGCLabel {
                visible: draftMode === "spiral"
                text: (missionItem.spiralOutputMode === 1 ? qsTr("Loiter") :
                        missionItem.spiralSplineAvailable ? qsTr("Spline") : qsTr("Spline · 普通航点拟合"))
                      + (missionItem.vtolSpiral && missionItem.transitionLoiter && missionItem.spiralOutputMode === 1
                         ? qsTr(" · 含前飞与悬停转换") : "")
                color: qgcPal.colorOrange
                Layout.fillWidth: true
                wrapMode: Text.Wrap
            }
            Repeater {
                model: draftMode ? Object.keys(draft) : []
                RowLayout {
                    required property string modelData
                    readonly property string key: modelData
                    readonly property var original: planner.draft[key]
                    Layout.fillWidth: true
                    QGCLabel {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        text: planner.fieldNames[key] || ({direction:"方向", altitudeMode:"高度参考", offsets:"偏移点", closeLoop:"闭合"})[key] || key
                    }
                    QGCTextField {
                        Layout.preferredWidth: ScreenTools.defaultFontPixelWidth * 9
                        visible: !!planner.fieldNames[key]
                        text: String(original ?? "")
                        onTextEdited: planner.draft[key] = text.trim() ? Number(text) : null
                    }
                    QGCLabel {
                        visible: !planner.fieldNames[key]
                        textFormat: Text.PlainText
                        text: key === "offsets" ? String(original?.length ?? 0)
                            : key === "direction" ? (["顺时针","逆时针"][original] || "—")
                            : key === "altitudeMode" ? (["相对","海拔","离地"][original] || "—")
                            : key === "closeLoop" ? (original ? "是" : "否") : "—"
                    }
                }
            }
            QGCLabel {
                Layout.fillWidth: true
                visible: text.length > 0
                textFormat: Text.PlainText
                text: draftError
                wrapMode: Text.Wrap
                color: qgcPal.colorOrange
            }
            RowLayout {
                PlanButton { text: qsTr("取消"); onClicked: planner.discard() }
                PlanButton {
                    Layout.fillWidth: true
                    text: qsTr("写入规划")
                    primary: true
                    onClicked: {
                        planner.draftError = missionItem.confirmDraft(planner.draft)
                        if (!planner.draftError) planner.draftMode = ""
                    }
                }
            }
        }

        // ---------------- Spiral ----------------
        Card {
            visible: missionItem.planMode === 1
            SectionTitle { title: missionItem.wingSpiral ? qsTr("固定翼 / 复合翼") : qsTr("多旋翼") }
            QGCComboBox {
                Layout.fillWidth: true
                model: [missionItem.spiralSplineAvailable ? qsTr("Spline · 样条航点") : qsTr("Spline · 普通航点拟合"), qsTr("Loiter · 半圈盘旋")]
                currentIndex: missionItem.spiralOutputMode
                onActivated: (index) => missionItem.spiralOutputMode = index
            }
            QGCCheckBox {
                visible: missionItem.vtolSpiral && missionItem.spiralOutputMode === 1
                text: qsTr("转前飞，结束转悬停")
                checked: missionItem.transitionLoiter
                onClicked: missionItem.transitionLoiter = checked
            }
            QGCCheckBox {
                visible: missionItem.spiralOutputMode === 1 && (!missionItem.wingSpiral ||
                         (missionItem.vtolSpiral && missionItem.transitionLoiter))
                text: qsTr("末端悬停 5 s")
                checked: missionItem.hoverAtEnd
                onClicked: missionItem.hoverAtEnd = checked
            }
            QGCLabel {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                visible: missionItem.wingSpiral || (missionItem.spiralOutputMode === 1 && missionItem.waypointCount === 0)
                text: missionItem.spiralOutputMode === 0
                      ? (missionItem.waypointCount ? qsTr("折线拟合 · 前飞可能偏离测线") : qsTr("拟合点过多，请减少圈数"))
                      : missionItem.waypointCount === 0 ? qsTr("检查半圈倍数及半径范围 1–2550 m")
                      : qsTr("菱形为出口引导点，前飞可能加圈")
                color: qgcPal.colorOrange
            }
            ParamRow { label: qsTr("首圈半径"); fact: missionItem.strategyFactForMode(1, "startRadius"); step: 1 }
            ParamRow { label: qsTr("航线间距"); fact: missionItem.strategyFactForMode(1, "spacing"); step: 1 }
            ParamRow { label: qsTr("圈数"); fact: missionItem.strategyFactForMode(1, "turns"); step: 0.5 }
            ParamRow { label: qsTr("旋转角度"); fact: missionItem.strategyFactForMode(1, "rotationAngle"); step: 1 }
            EnumSelector { fact: missionItem.strategyFactForMode(1, "direction") }
        }

        Card {
            visible: missionItem.planMode === 1
            SectionTitle { title: qsTr("飞行设置") }
            ParamRow { visible: !missionItem.wingSpiral; label: qsTr("飞行速度"); fact: missionItem.strategyFactForMode(1, "flightSpeed"); step: 0.5 }
            ParamRow { visible: !missionItem.wingSpiral; label: qsTr("最大坡度"); fact: missionItem.strategyFactForMode(1, "maxBankAngle") }
            ParamRow { label: qsTr("飞行高度"); fact: missionItem.strategyFactForMode(1, "altitude") }
            AltitudeModeRow { modeFact: missionItem.strategyFactForMode(1, "altitudeMode") }
            QGCLabel {
                Layout.fillWidth: true
                visible: missionItem.wingSpiral || _spiralSpeedWarning
                wrapMode: Text.Wrap
                color: qgcPal.colorOrange
                text: missionItem.wingSpiral
                      ? qsTr("沿用巡航设置 · 核对转弯半径 %1 m").arg(_spiralFirstArcRadius.toFixed(1))
                      : qsTr("全程限速 %1 m/s").arg(_spiralSuggestedMaxSpeed.toFixed(1))
            }
        }

        // ---------------- Custom ----------------
        Card {
            visible: missionItem.planMode === 3
            SectionTitle { title: qsTr("飞行设置") }
            QGCLabel {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: missionItem.waypointCount > 0
                      ? qsTr("已接收 %1 个航点").arg(missionItem.waypointCount)
                      : qsTr("请通过语音或文件导入航点")
                font.pointSize: ScreenTools.defaultFontPointSize
                color: missionItem.waypointCount > 0 ? qgcPal.text : qgcPal.colorOrange
            }
            ParamRow { label: qsTr("飞行速度"); fact: missionItem.strategyFactForMode(3, "flightSpeed"); step: 0.5 }
            ParamRow { label: qsTr("飞行高度"); fact: missionItem.strategyFactForMode(3, "altitude"); step: 1 }
            AltitudeModeRow { modeFact: missionItem.strategyFactForMode(3, "altitudeMode") }
        }

        // ---------------- Expanding square ----------------
        Card {
            visible: missionItem.planMode === 4
            SectionTitle { title: qsTr("航线参数") }
            ParamRow { label: qsTr("航线间距"); fact: missionItem.strategyFactForMode(4, "spacing"); step: 1 }
            ParamRow { label: qsTr("边数"); fact: missionItem.strategyFactForMode(4, "legs"); step: 1 }
            ParamRow { label: qsTr("旋转角度"); fact: missionItem.strategyFactForMode(4, "rotationAngle"); step: 1 }
            EnumSelector { fact: missionItem.strategyFactForMode(4, "direction") }
        }
        Card {
            visible: missionItem.planMode === 4
            SectionTitle { title: qsTr("飞行设置") }
            ParamRow { label: qsTr("飞行速度"); fact: missionItem.strategyFactForMode(4, "flightSpeed"); step: 0.5 }
            ParamRow { label: qsTr("飞行高度"); fact: missionItem.strategyFactForMode(4, "altitude"); step: 1 }
            AltitudeModeRow { modeFact: missionItem.strategyFactForMode(4, "altitudeMode") }
        }

        Card {
            visible: missionItem.planMode !== 0
            StatsRow {}
            PlanButton {
                Layout.fillWidth: true
                visible: !missionItem.offlineVoice
                text: missionItem.safetyReviewBusy ? qsTr("复核中…") : qsTr("AI 风险复核 · 仅供参考")
                enabled: !missionItem.safetyReviewBusy && missionItem.readyForSaveState === 0
                onClicked: missionItem.reviewSafety()
            }
            QGCLabel {
                Layout.fillWidth: true
                visible: text.length > 0
                text: missionItem.safetyReviewText || ""
                wrapMode: Text.WordWrap
                textFormat: Text.PlainText
                font.pointSize: ScreenTools.defaultFontPointSize
                color: "#FFB300"
            }
        }
    }
}
