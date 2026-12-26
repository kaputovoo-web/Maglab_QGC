pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import QGC
import QGroundControl

Rectangle {
    id: root
    color: "#F6F9FB"

    readonly property var config: MagSurveySettings
    readonly property var sensor: SimpleTest

    property int draftMode: 0
    property int draftScalarProtocol: MagSurveySettings.Ascii
    property int draftTransport: 0
    property string draftLocalAddress: "0.0.0.0"
    property string draftLocalPort: "14551"
    property string draftRemoteAddress: "127.0.0.1"
    property string draftRemotePort: "14551"
    property string draftInterval: "1000"
    property bool draftHeartbeat: true
    property bool draftAutoCollect: true
    property bool draftAutoSave: false
    property bool draftAutoNumber: false
    property string draftPrefix: ""
    property string applyStatus: ""
    property string applyError: ""

    readonly property bool dirty: connectionDirty || draftAutoNumber !== config.autoNumberTasks ||
                                  draftPrefix.trim() !== config.taskPrefix
    readonly property bool connectionDirty: draftMode !== config.mode ||
                                  draftScalarProtocol !== config.scalarProtocol ||
                                  draftTransport !== config.transport ||
                                  draftLocalAddress !== config.localAddress ||
                                  draftLocalPort !== String(config.localPort) ||
                                  draftRemoteAddress !== config.remoteAddress ||
                                  draftRemotePort !== String(config.remotePort) ||
                                  draftInterval !== String(config.requestIntervalMs) ||
                                  draftHeartbeat !== config.heartbeatEnabled ||
                                  draftAutoCollect !== config.autoCollect ||
                                  draftAutoSave !== config.autoSave

    onDirtyChanged: {
        applyError = ""
        applyStatus = ""
    }
    property bool showAI: false
    property double nowMs: Date.now()
    readonly property bool online: sensor.collectionActive && sensor.surveyMode === config.mode &&
                                   sensor.lastSampleMs > 0 && nowMs - sensor.lastSampleMs < 3000
    readonly property bool localNeeded: draftTransport !== 1
    readonly property bool remoteNeeded: draftTransport === 1 || (draftTransport === 0 && draftHeartbeat)

    Timer { interval: 500; repeat: true; running: root.visible; onTriggered: root.nowMs = Date.now() }

    Component.onCompleted: syncDraft()

    function syncDraft() {
        draftMode = config.mode
        draftScalarProtocol = config.scalarProtocol
        draftTransport = config.transport
        draftLocalAddress = config.localAddress
        draftLocalPort = String(config.localPort)
        draftRemoteAddress = config.remoteAddress
        draftRemotePort = String(config.remotePort)
        draftInterval = String(config.requestIntervalMs)
        draftHeartbeat = config.heartbeatEnabled
        draftAutoCollect = config.autoCollect
        draftAutoSave = config.autoSave
        draftAutoNumber = config.autoNumberTasks
        draftPrefix = config.taskPrefix
        applyStatus = ""
        applyError = ""
    }

    function selectMode(mode) {
        if (draftMode === mode) return
        draftMode = mode
        // Match the C++ defaults while preserving explicitly edited ports.
        if (mode === 1) {
            if (Number(draftLocalPort) === 14551) draftLocalPort = "13551"
            if (Number(draftRemotePort) === 14551) draftRemotePort = "13551"
        } else {
            if (Number(draftLocalPort) === 13551) draftLocalPort = "14551"
            if (Number(draftRemotePort) === 13551) draftRemotePort = "14551"
        }
    }

    function validNumber(value, low, high) {
        return /^[0-9]+$/.test(value) && Number(value) >= low && Number(value) <= high
    }

    function applyDraft(connectNow) {
        applyStatus = ""
        if (sensor.saveFlag) return
        applyError = sensor.validateEndpoint(draftTransport, draftLocalAddress, draftRemoteAddress, draftHeartbeat)
        if (applyError) return
        if ((localNeeded && !validNumber(draftLocalPort, 1, 65535)) ||
            (remoteNeeded && !validNumber(draftRemotePort, 1, 65535))) {
            applyError = qsTr("端口范围 1–65535")
            return
        }
        if (draftHeartbeat && !validNumber(draftInterval, 100, 60000)) {
            applyError = qsTr("心跳间隔范围 100–60000 ms")
            return
        }
        if (!config.applyTaskNaming(draftAutoNumber, draftPrefix)) {
            applyError = qsTr("任务前缀保存失败，请检查名称和写入权限")
            return
        }
        if (connectionDirty) config.applyConfiguration(draftMode, draftTransport,
                                  localNeeded ? draftLocalAddress.trim() : config.localAddress,
                                  validNumber(draftLocalPort, 1, 65535) ? Number(draftLocalPort) : config.localPort,
                                  remoteNeeded ? draftRemoteAddress.trim() : config.remoteAddress,
                                  validNumber(draftRemotePort, 1, 65535) ? Number(draftRemotePort) : config.remotePort,
                                  draftHeartbeat ? Number(draftInterval) : config.requestIntervalMs,
                                  draftHeartbeat, draftAutoCollect, draftAutoCollect && draftAutoSave,
                                  draftScalarProtocol)
        syncDraft()
        if (connectNow && !sensor.collectionActive) sensor.startCollection()
        applyStatus = qsTr("配置已保存")
    }

    function reading(value) {
        return online && Number.isFinite(value) ? value.toFixed(3) : "—"
    }

    Flickable {
        id: settingsScroll
        anchors.fill: parent
        clip: true
        contentHeight: body.implicitHeight + 32
        function revealAI() {
            if (!root.showAI || !aiPanel.item) return
            cancelFlick()
            contentY = Math.max(0, Math.min(body.y + aiHeader.y - 12, contentHeight - height))
        }
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar {}
        ColumnLayout {
            id: body
            width: Math.min(1120, parent.width - 32)
            x: (parent.width - width) / 2
            y: 16
            spacing: 14
            GridLayout {
                Layout.fillWidth: true
                columns: root.width >= 860 ? 2 : 1
                columnSpacing: 14
                rowSpacing: 14
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 520
                    Layout.alignment: Qt.AlignTop
                    spacing: 14
                    MagUi.Card {
                        RowLayout {
                            MagUi.Heading { text: qsTr("航磁系统") }
                            MagUi.Caption {
                                text: root.sensor.saveFlag ? qsTr("录制中 · 配置锁定") : root.dirty ? qsTr("未保存") : root.applyStatus
                                color: root.dirty || root.sensor.saveFlag ? "#AB5A1F" : "#087B7B"
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            enabled: !root.sensor.saveFlag
                            spacing: 10
                            RowLayout {
                                Repeater {
                                    model: [qsTr("标量"), qsTr("矢量")]
                                    MagUi.Action {
                                        Layout.fillWidth: true
                                        required property int index
                                        required property string modelData
                                        text: modelData
                                        primary: root.draftMode === index
                                        onClicked: root.selectMode(index)
                                    }
                                }
                            }
                            GridLayout {
                                Layout.fillWidth: true
                                columns: 2
                                rowSpacing: 8
                                columnSpacing: 12
                                MagUi.Caption {
                                    visible: root.draftMode === MagSurveySettings.Scalar
                                    text: qsTr("标量协议")
                                }
                                RowLayout {
                                    visible: root.draftMode === MagSurveySettings.Scalar
                                    Layout.fillWidth: true
                                    MagUi.Action {
                                        Layout.fillWidth: true
                                        text: "ASCII"
                                        primary: root.draftScalarProtocol === MagSurveySettings.Ascii
                                        onClicked: root.draftScalarProtocol = MagSurveySettings.Ascii
                                    }
                                    MagUi.Action {
                                        Layout.fillWidth: true
                                        text: qsTr("十六进制")
                                        primary: root.draftScalarProtocol === MagSurveySettings.FusionBinary
                                        onClicked: root.draftScalarProtocol = MagSurveySettings.FusionBinary
                                    }
                                }
                                MagUi.Caption { text: qsTr("连接方式") }
                                MagUi.Choice {
                                    Layout.fillWidth: true
                                    model: ["UDP", qsTr("TCP 客户端"), qsTr("TCP 服务端")]
                                    currentIndex: root.draftTransport
                                    onActivated: index => root.draftTransport = index
                                }
                                MagUi.Caption { visible: root.localNeeded; text: qsTr("本地 IP") }
                                MagUi.Field {
                                    visible: root.localNeeded
                                    Layout.fillWidth: true
                                    text: root.draftLocalAddress
                                    onTextEdited: root.draftLocalAddress = text
                                }
                                MagUi.Caption { visible: root.localNeeded; text: qsTr("监听端口") }
                                MagUi.Field {
                                    visible: root.localNeeded
                                    Layout.fillWidth: true
                                    text: root.draftLocalPort
                                    inputMethodHints: Qt.ImhDigitsOnly
                                    onTextEdited: root.draftLocalPort = text
                                }
                                MagUi.Caption { text: qsTr("F8 心跳") }
                                MagUi.Toggle { checked: root.draftHeartbeat; onToggled: root.draftHeartbeat = checked }
                                MagUi.Caption { visible: root.remoteNeeded; text: root.draftTransport === 1 ? qsTr("服务端地址") : qsTr("目标 IP") }
                                MagUi.Field {
                                    visible: root.remoteNeeded
                                    Layout.fillWidth: true
                                    text: root.draftRemoteAddress
                                    onTextEdited: root.draftRemoteAddress = text
                                }
                                MagUi.Caption { visible: root.remoteNeeded; text: qsTr("目标端口") }
                                MagUi.Field {
                                    visible: root.remoteNeeded
                                    Layout.fillWidth: true
                                    text: root.draftRemotePort
                                    inputMethodHints: Qt.ImhDigitsOnly
                                    onTextEdited: root.draftRemotePort = text
                                }
                                MagUi.Caption { visible: root.draftHeartbeat; text: qsTr("间隔 (ms)") }
                                MagUi.Field {
                                    visible: root.draftHeartbeat
                                    Layout.fillWidth: true
                                    text: root.draftInterval
                                    inputMethodHints: Qt.ImhDigitsOnly
                                    onTextEdited: root.draftInterval = text
                                }
                            }
                            RowLayout {
                                MagUi.Caption { text: qsTr("自动采集") }
                                MagUi.Toggle {
                                    checked: root.draftAutoCollect
                                    onToggled: {
                                        root.draftAutoCollect = checked
                                        if (!checked) root.draftAutoSave = false
                                    }
                                }
                                Item { Layout.fillWidth: true }
                                MagUi.Caption { text: qsTr("自动保存") }
                                MagUi.Toggle {
                                    enabled: root.draftAutoCollect
                                    checked: root.draftAutoSave
                                    onToggled: root.draftAutoSave = checked
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10
                                MagUi.Caption { text: qsTr("任务自动编号") }
                                MagUi.Toggle {
                                    objectName: "autoNumberTasks"
                                    checked: root.draftAutoNumber
                                    onToggled: {
                                        root.draftAutoNumber = checked
                                        root.applyError = ""
                                        if (checked && !root.draftPrefix) prefixField.forceActiveFocus()
                                    }
                                }
                                MagUi.Field {
                                    id: prefixField
                                    objectName: "taskPrefix"
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 50
                                    visible: root.draftAutoNumber
                                    text: root.draftPrefix
                                    placeholderText: qsTr("任务前缀")
                                    maximumLength: 48
                                    onTextEdited: { root.draftPrefix = text; root.applyError = "" }
                                }
                                MagUi.Caption { visible: root.draftAutoNumber; text: "_001…" }
                                Item { visible: !root.draftAutoNumber; Layout.fillWidth: true }
                            }
                            MagUi.Caption {
                                Layout.fillWidth: true
                                visible: !!text
                                text: root.applyError
                                color: "#BD3648"
                                wrapMode: Text.Wrap
                            }
                            RowLayout {
                                MagUi.Action { text: qsTr("还原"); enabled: root.dirty; onClicked: root.syncDraft() }
                                Item { Layout.fillWidth: true }
                                MagUi.Action { text: qsTr("保存"); enabled: root.dirty; onClicked: root.applyDraft(false) }
                                MagUi.Action {
                                    primary: true
                                    visible: root.connectionDirty || !root.dirty || !root.sensor.collectionActive
                                    text: root.dirty ? qsTr("保存并连接") : root.sensor.collectionActive ? qsTr("断开") : qsTr("连接")
                                    onClicked: {
                                        if (root.dirty) root.applyDraft(true)
                                        else if (root.sensor.collectionActive) root.sensor.stopCollection()
                                        else root.sensor.startCollection()
                                    }
                                }
                            }
                        }
                    }
                    MagUi.Card {
                        MagUi.Heading { text: qsTr("数据存储") }
                        MagUi.Caption {
                            Layout.fillWidth: true
                            text: root.sensor.dataDirectory || qsTr("存储不可用")
                            wrapMode: Text.WrapAnywhere
                        }
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 520
                    Layout.alignment: Qt.AlignTop
                    spacing: 14
                    MagUi.Card {
                        RowLayout {
                            MagUi.Heading { text: root.sensor.connectionState }
                            MagUi.Caption {
                                text: root.online ? qsTr("数据接收中") : qsTr("暂无数据")
                                color: root.online ? "#087B7B" : "#61778B"
                            }
                        }
                        GridLayout {
                            columns: 3
                            Layout.fillWidth: true
                            rowSpacing: 16
                            MagUi.Readout { label: qsTr("采样率"); value: (root.online ? root.sensor.sampleRateHz.toFixed(1) : "0") + " Hz" }
                            MagUi.Readout { label: qsTr("采样数"); value: String(root.sensor.sampleCount) }
                            MagUi.Readout { label: qsTr("心跳数"); value: String(root.sensor.heartbeatCount) }
                            MagUi.Readout { label: qsTr("接收帧数"); value: String(root.sensor.packetCount) }
                            MagUi.Readout { label: qsTr("最近采样"); value: root.sensor.collectionActive && root.sensor.lastSampleMs ? Qt.formatTime(new Date(root.sensor.lastSampleMs), "hh:mm:ss") : "—" }
                            MagUi.Readout { label: qsTr("最近心跳"); value: root.sensor.lastHeartbeatMs ? Qt.formatTime(new Date(root.sensor.lastHeartbeatMs), "hh:mm:ss") : "—" }
                        }
                        GridLayout {
                            visible: root.config.mode === MagSurveySettings.Scalar &&
                                     root.config.scalarProtocol === MagSurveySettings.FusionBinary
                            columns: 3
                            Layout.fillWidth: true
                            MagUi.Readout { label: qsTr("帧序号"); value: root.sensor.binarySequence < 0 ? "—" : String(root.sensor.binarySequence) }
                            MagUi.Readout { label: qsTr("CRC 错误"); value: String(root.sensor.binaryCrcErrors) }
                            MagUi.Readout { label: qsTr("格式错误"); value: String(root.sensor.binaryFormatErrors) }
                        }
                        MagUi.Caption { visible: !!text; Layout.fillWidth: true; wrapMode: Text.Wrap; text: root.sensor.errorString; color: "#BD3648" }
                        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: "#E2EAF0" }
                        GridLayout {
                            Layout.fillWidth: true
                            columns: 3
                            Repeater {
                                model: root.sensor.surveyMode === 1 ? ["fg1x", "fg1y", "fg1z", "fg2x", "fg2y", "fg2z"] : ["scalar1", "scalar2", "D"]
                                MagUi.Readout {
                                    required property string modelData
                                    label: (modelData === "scalar1" ? "B1" : modelData === "scalar2" ? "B2" : modelData.toUpperCase()) + " · nT"
                                    value: root.reading(modelData === "D" ? root.sensor.scalar1 - root.sensor.scalar2 : root.sensor[modelData])
                                }
                            }
                        }
                    }
                    MagUi.Card {
                        MagUi.Heading { text: qsTr("磁图与照片") }
                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            columnSpacing: 12
                            rowSpacing: 8
                            MagUi.Caption { text: qsTr("插值算法") }
                            MagUi.Choice {
                                Layout.fillWidth: true
                                model: ["tri", "linear", "nearest", "cubic", "rbf"]
                                currentIndex: Math.max(0, model.indexOf(root.config.magMapInterpolation))
                                onActivated: (index) => root.config.magMapInterpolation = model[index]
                            }
                            MagUi.Caption { text: qsTr("分级数") }
                            MagUi.Field {
                                Layout.fillWidth: true
                                text: root.config.magMapLevels
                                inputMethodHints: Qt.ImhDigitsOnly
                                onEditingFinished: root.config.magMapLevels = parseInt(text) || 30
                            }
                            MagUi.Caption { text: qsTr("网格尺寸") }
                            MagUi.Field {
                                Layout.fillWidth: true
                                text: root.config.magMapGridSize
                                inputMethodHints: Qt.ImhDigitsOnly
                                onEditingFinished: root.config.magMapGridSize = parseInt(text) || 200
                            }
                            MagUi.Caption { text: qsTr("照片叠加姿态") }
                            MagUi.Choice {
                                Layout.fillWidth: true
                                model: [qsTr("仅旋转偏航角"), qsTr("全部姿态")]
                                currentIndex: root.config.photoAttitudeMode === "full" ? 1 : 0
                                onActivated: (index) => root.config.photoAttitudeMode = index === 1 ? "full" : "yaw"
                            }
                            MagUi.Caption { text: qsTr("相机水平 FOV (°)") }
                            MagUi.Field {
                                Layout.fillWidth: true
                                text: root.config.photoHfov.toFixed(2)
                                inputMethodHints: Qt.ImhFormattedNumbersOnly
                                onEditingFinished: root.config.photoHfov = Math.max(1, Math.min(179, parseFloat(text) || 71.9))
                            }
                            MagUi.Caption { text: qsTr("相机垂直 FOV (°)") }
                            MagUi.Field {
                                Layout.fillWidth: true
                                text: root.config.photoVfov.toFixed(2)
                                inputMethodHints: Qt.ImhFormattedNumbersOnly
                                onEditingFinished: root.config.photoVfov = Math.max(1, Math.min(179, parseFloat(text) || 49.3))
                            }
                            MagUi.Caption { text: qsTr("B 最小值 (nT)") }
                            MagUi.Field {
                                Layout.fillWidth: true
                                placeholderText: qsTr("自动读取磁图")
                                text: root.config.photoMagMin
                                inputMethodHints: Qt.ImhFormattedNumbersOnly
                                onEditingFinished: root.config.photoMagMin = text
                            }
                            MagUi.Caption { text: qsTr("B 最大值 (nT)") }
                            MagUi.Field {
                                Layout.fillWidth: true
                                placeholderText: qsTr("自动读取磁图")
                                text: root.config.photoMagMax
                                inputMethodHints: Qt.ImhFormattedNumbersOnly
                                onEditingFinished: root.config.photoMagMax = text
                            }
                        }
                    }
                }
            }
            RowLayout {
                id: aiHeader
                Layout.fillWidth: true
                MagUi.Heading { text: qsTr("AI 设置") }
                MagUi.Action {
                    objectName: "toggleAISettings"
                    text: root.showAI ? qsTr("收起") : qsTr("展开")
                    primary: root.showAI
                    onClicked: {
                        forceActiveFocus()
                        root.showAI = !root.showAI
                    }
                }
            }
            Loader {
                id: aiPanel
                Layout.fillWidth: true
                objectName: "aiSettingsPanel"
                Layout.preferredHeight: item?.implicitHeight ?? 0
                visible: status === Loader.Ready
                onLoaded: Qt.callLater(settingsScroll.revealAI)
                onImplicitHeightChanged: if (visible) Qt.callLater(settingsScroll.revealAI)
                active: root.showAI
                source: "qrc:/maglab/LLMSettingsPage.qml"
            }
            MagUi.Caption {
                visible: aiPanel.status === Loader.Error
                text: qsTr("AI 设置加载失败")
                color: "#AB5A1F"
            }
        }
    }
}
