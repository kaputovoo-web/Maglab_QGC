pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import QGC
import QGroundControl
import QGroundControl.Controls

Item {
    id: root
    property real scrollOffset: 0
    property bool twinMode: false
    Connections {
        target: root.activeController
        function onFinished(success) {
            const controller = root.activeController
            if (success) Qt.callLater(root.refreshFiles)
            if (success && root.twinMode && controller.outputPath) {
                MagTwinSession.publish("compensation", {corrected: controller.outputPath,
                    original: controller.targetPath || controller.trainingPath,
                    algorithm: root.compensationMode === 1 ? "ITL-ACNN" : "AMC"})
            }
        }
    }
    readonly property color _ink: "#102A43"
    readonly property color _muted: "#536D82"
    readonly property color _line: "#DDE7EF"
    readonly property real _gap: 12
    readonly property real _pad: 14
    readonly property real _radius: 11

    readonly property var sensor: SimpleTest
    readonly property int compensationMode: sensor.surveyMode
    readonly property var activeController: compensationMode === 1 ? itlacnn : compensation
    property bool hideHistory: false
    property bool hideResult: false
    function clearPlots() {
        hideHistory = true
        hideResult = true
    }
    Connections {
        target: root.activeController
        function onSeriesChanged() { root.hideResult = false }
    }
    property var savedFiles: []
    property string historyPath: ""
    property var historyData: ({})
    property int historyColumn: -1
    property bool historyRemoveMean: false
    property int compTrainingIndex: 0
    property int compTargetIndex: 0
    property int compPumpIndex: 0
    property int itlTrainingIndex: 0
    property int itlTargetIndex: 0

    function pathInFiles(files, path) {
        if (!files || path === "") return false
        for (var i = 0; i < files.length; ++i) {
            if (files[i].path === path) return true
        }
        return false
    }
    function firstFile(files, index) {
        if (!files || files.length === 0) return ""
        // A just-exported (or older invalid) correction must not become the default training input.
        const raw = files.find(file => file.kind === "raw")
        return raw?.path || files[Math.min(Math.max(0, index), files.length - 1)].path
    }
    property bool reloadHistory: true
    MagLabFileQuery {
        id: fileQuery
        onReady: result => {
            if (result.mode !== root.compensationMode) return
            root.savedFiles = result.surveys
            const files = root.savedFiles
            const controller = root.activeController
            const vector = root.compensationMode === 1
            if (!root.pathInFiles(files, controller.trainingPath))
                controller.trainingPath = root.firstFile(files, vector ? root.itlTrainingIndex : root.compTrainingIndex)
            if (!root.pathInFiles(files, controller.targetPath))
                controller.targetPath = root.firstFile(files, vector ? root.itlTargetIndex : root.compTargetIndex)
            const path = root.pathInFiles(files, root.historyPath) ? root.historyPath : root.firstFile(files, 0)
            if (path !== root.historyPath || root.reloadHistory) {
                if (root.historyPath !== path) root.historyColumn = -1
                root.historyPath = path
                root.loadHistory()
            }
        }
    }
    MagLabFileQuery {
        id: historyQuery
        onReady: result => {
            root.historyData = result
            root.historyColumn = result.column ?? -1
            historyChannel.currentIndex = root.historyColumn - 1
        }
    }
    function refreshFiles() {
        fileQuery.refresh("", compensationMode)
    }
    function resetMode() {
        hideResult = true
        historyColumn = -1
        compTrainingIndex = 0
        compTargetIndex = 0
        itlTrainingIndex = 0
        itlTargetIndex = 0
        historyPath = ""
        compensation.trainingPath = ""
        compensation.targetPath = ""
        itlacnn.trainingPath = ""
        itlacnn.targetPath = ""
        historyQuery.cancel()
        historyData = ({})
        savedFiles = []
        reloadHistory = true
        refreshFiles()
    }
    function loadHistory() {
        reloadHistory = false
        hideHistory = false
        historyData = ({})
        if (historyPath) historyQuery.loadHistory(historyPath, historyColumn, historyRemoveMean)
        else historyQuery.cancel()
    }
    Component.onCompleted: refreshFiles()
    Connections {
        target: MagLabPaths
        function onFileRestored(path) {
            if (path.includes("/survey/")) Qt.callLater(root.refreshFiles)
        }
        function onSurveyPathChanged(oldPath, newPath) {
            if (!newPath && root.historyPath === oldPath) {
                historyQuery.cancel()
                root.historyData = ({})
            }
            if (root.historyPath === oldPath) {
                root.historyPath = newPath
                if (historyQuery.busy) root.loadHistory()
            }
            Qt.callLater(root.refreshFiles)
        }
    }
    Connections {
        target: MagSurveySettings
        function onModeChanged() { Qt.callLater(root.resetMode) }
    }

    QGCPalette { id: qgcPal; colorGroupEnabled: true }

    AMCCompensationController { id: compensation }
    ITLACNNCompensationController { id: itlacnn }

    readonly property bool stacked: width < 940

    component SectionTitle: MagUi.SectionLabel {}

    component Card: Rectangle {
        id: card
        default property alias content: body.data
        Layout.fillWidth: true
        implicitHeight: body.implicitHeight + root._pad * 2
        color: "#FFFFFF"
        radius: root._radius
        border.width: 1
        border.color: root._line
        ColumnLayout {
            id: body
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: root._pad
            spacing: root._gap
        }
    }

    Flickable {
        anchors.fill: parent
        contentHeight: content.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar {}
        onContentYChanged: root.scrollOffset = contentY

        GridLayout {
            id: content
            width: parent.width - 6
            columns: root.stacked ? 1 : 2
            columnSpacing: root._gap
            rowSpacing: root._gap

            ColumnLayout {
                Layout.alignment: Qt.AlignTop
                Layout.fillWidth: root.stacked
                Layout.preferredWidth: root.stacked ? -1 : Math.min(410, root.width * 0.36)
                spacing: root._gap
                Card {
                    visible: root.compensationMode === 0
                    SectionTitle { text: qsTr("AMC 参数") }
                    GridLayout {
                        Layout.fillWidth: true
                        columns: 2
                        columnSpacing: 14
                        rowSpacing: 8
                        MagUi.FieldLabel { text: qsTr("训练数据") }
                        MagFilePicker {
                            Layout.fillWidth: true
                            model: root.savedFiles
                            locked: true
                            onRefreshRequested: root.refreshFiles()
                            currentIndex: root.savedFiles.findIndex(file => file.path === compensation.trainingPath)
                            onActivated: (index) => {
                                root.compTrainingIndex = index
                                if (index >= 0 && index < root.savedFiles.length)
                                    compensation.trainingPath = root.savedFiles[index].path
                            }
                        }
                        MagUi.FieldLabel { text: qsTr("目标数据") }
                        MagFilePicker {
                            Layout.fillWidth: true
                            model: root.savedFiles
                            locked: true
                            onRefreshRequested: root.refreshFiles()
                            currentIndex: root.savedFiles.findIndex(file => file.path === compensation.targetPath)
                            onActivated: (index) => {
                                root.compTargetIndex = index
                                if (index >= 0 && index < root.savedFiles.length)
                                    compensation.targetPath = root.savedFiles[index].path
                            }
                        }
                        MagUi.FieldLabel { text: qsTr("光泵") }
                        MagUi.Choice {
                            Layout.fillWidth: true
                            model: [qsTr("光泵1"), qsTr("光泵2")]
                            currentIndex: root.compPumpIndex
                            onActivated: (index) => {
                                root.compPumpIndex = index
                                compensation.pumpIndex = index
                            }
                        }

                        MagUi.FieldLabel { text: qsTr("算法") }
                        MagUi.Choice {
                            Layout.fillWidth: true
                            model: [qsTr("AMC / TL-28")]
                            currentIndex: 0
                            onActivated: (index) => compensation.algorithm = "amc"
                        }
                        MagUi.FieldLabel { text: qsTr("采样率 (Hz)") }
                        MagUi.Field {
                            Layout.fillWidth: true
                            text: compensation.sampleRate.toFixed(0)
                            inputMethodHints: Qt.ImhFormattedNumbersOnly
                            onEditingFinished: compensation.sampleRate = Math.max(1, parseFloat(text) || 20)
                        }
                        MagUi.FieldLabel { text: qsTr("截止频率 (Hz)") }
                        MagUi.Field {
                            Layout.fillWidth: true
                            text: compensation.cutoff.toFixed(2)
                            inputMethodHints: Qt.ImhFormattedNumbersOnly
                            onEditingFinished: compensation.cutoff = Math.max(0.01, parseFloat(text) || 1.0)
                        }
                        MagUi.FieldLabel { text: qsTr("λ") }
                        MagUi.Field {
                            Layout.fillWidth: true
                            text: compensation.lambda.toFixed(2)
                            inputMethodHints: Qt.ImhFormattedNumbersOnly
                            onEditingFinished: compensation.lambda = Math.max(0, parseFloat(text) || 0.1)
                        }
                        MagUi.FieldLabel { text: qsTr("迭代") }
                        MagUi.Field {
                            Layout.fillWidth: true
                            text: compensation.maxIter.toFixed(0)
                            inputMethodHints: Qt.ImhFormattedNumbersOnly
                            onEditingFinished: compensation.maxIter = Math.max(1, parseInt(text) || 50)
                        }
                        MagUi.FieldLabel { text: qsTr("Huber k") }
                        MagUi.Field {
                            Layout.fillWidth: true
                            text: compensation.huberK.toFixed(3)
                            inputMethodHints: Qt.ImhFormattedNumbersOnly
                            onEditingFinished: compensation.huberK = Math.max(0.1, parseFloat(text) || 1.345)
                        }
                    }
                    MagUi.Action {
                        Layout.fillWidth: true
                        text: compensation.busy ? qsTr("AMC 计算中…") : qsTr("训练并应用 AMC")
                        primary: true
                        enabled: !compensation.busy &&
                                 compensation.trainingPath !== "" &&
                                 compensation.targetPath !== ""
                        onClicked: compensation.run()
                    }
                }
                Card {
                    visible: root.compensationMode === 1
                    SectionTitle { text: qsTr("ITL-ACNN 参数") }
                    Text {
                        Layout.fillWidth: true
                        visible: !itlacnn.libtorchAvailable
                        text: qsTr("未安装 LibTorch，矢量补偿不可用")
                        color: "#C53030"
                        wrapMode: Text.WordWrap
                        font.pixelSize: 13
                    }
                    GridLayout {
                        Layout.fillWidth: true
                        columns: 2
                        columnSpacing: 14
                        rowSpacing: 8
                        MagUi.FieldLabel { text: qsTr("训练数据") }
                        MagFilePicker {
                            Layout.fillWidth: true
                            model: root.savedFiles
                            locked: true
                            onRefreshRequested: root.refreshFiles()
                            currentIndex: root.savedFiles.findIndex(file => file.path === itlacnn.trainingPath)
                            onActivated: (index) => {
                                root.itlTrainingIndex = index
                                if (index >= 0 && index < root.savedFiles.length)
                                    itlacnn.trainingPath = root.savedFiles[index].path
                            }
                        }
                        MagUi.FieldLabel { text: qsTr("目标数据") }
                        MagFilePicker {
                            Layout.fillWidth: true
                            model: root.savedFiles
                            locked: true
                            onRefreshRequested: root.refreshFiles()
                            currentIndex: root.savedFiles.findIndex(file => file.path === itlacnn.targetPath)
                            onActivated: (index) => {
                                root.itlTargetIndex = index
                                if (index >= 0 && index < root.savedFiles.length)
                                    itlacnn.targetPath = root.savedFiles[index].path
                            }
                        }
                        MagUi.FieldLabel { text: qsTr("采样率 (Hz)") }
                        MagUi.Field {
                            Layout.fillWidth: true
                            text: itlacnn.sampleRate.toFixed(0)
                            inputMethodHints: Qt.ImhFormattedNumbersOnly
                            onEditingFinished: itlacnn.sampleRate = Math.max(1, parseFloat(text) || 20)
                        }
                        MagUi.FieldLabel { text: qsTr("截止频率 (Hz)") }
                        MagUi.Field {
                            Layout.fillWidth: true
                            text: itlacnn.cutoff.toFixed(2)
                            inputMethodHints: Qt.ImhFormattedNumbersOnly
                            onEditingFinished: itlacnn.cutoff = Math.max(0.01, parseFloat(text) || 1.0)
                        }
                        MagUi.FieldLabel { text: qsTr("训练轮数") }
                        MagUi.Field {
                            Layout.fillWidth: true
                            text: itlacnn.epochs.toFixed(0)
                            inputMethodHints: Qt.ImhFormattedNumbersOnly
                            onEditingFinished: itlacnn.epochs = Math.max(1, parseInt(text) || 50)
                        }
                        MagUi.FieldLabel { text: qsTr("批大小") }
                        MagUi.Field {
                            Layout.fillWidth: true
                            text: itlacnn.batchSize.toFixed(0)
                            inputMethodHints: Qt.ImhFormattedNumbersOnly
                            onEditingFinished: itlacnn.batchSize = Math.max(1, parseInt(text) || 256)
                        }
                        MagUi.FieldLabel { text: qsTr("学习率") }
                        MagUi.Field {
                            Layout.fillWidth: true
                            text: itlacnn.learningRate.toExponential(2)
                            inputMethodHints: Qt.ImhFormattedNumbersOnly
                            onEditingFinished: itlacnn.learningRate = Math.max(1e-7, parseFloat(text) || 0.001)
                        }
                        MagUi.FieldLabel { text: qsTr("L2") }
                        MagUi.Field {
                            Layout.fillWidth: true
                            text: itlacnn.weightDecay.toFixed(3)
                            inputMethodHints: Qt.ImhFormattedNumbersOnly
                            onEditingFinished: itlacnn.weightDecay = Math.max(0, parseFloat(text) || 0.05)
                        }
                        MagUi.FieldLabel { text: qsTr("梯度裁剪") }
                        MagUi.Field {
                            Layout.fillWidth: true
                            text: itlacnn.gradClip.toFixed(2)
                            inputMethodHints: Qt.ImhFormattedNumbersOnly
                            onEditingFinished: itlacnn.gradClip = Math.max(0.01, parseFloat(text) || 1.0)
                        }

                    }
                    MagUi.Action {
                        Layout.fillWidth: true
                        text: itlacnn.busy ? qsTr("ITL-ACNN 计算中…") : qsTr("训练并应用 ITL-ACNN")
                        primary: true
                        enabled: itlacnn.libtorchAvailable && !itlacnn.busy &&
                                 itlacnn.trainingPath !== "" && itlacnn.targetPath !== ""
                        onClicked: itlacnn.run()
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                spacing: root._gap
                Card {
                    RowLayout {
                        Layout.fillWidth: true
                        SectionTitle { text: qsTr("原始曲线") }
                        Item { Layout.fillWidth: true }
                        MagUi.Choice {
                            id: timeMode
                            Layout.preferredWidth: 116
                            model: ["Time (s)", "HHMMSS"]
                            font.family: "Times New Roman"
                        }
                        FigureSaveButton { figure: historyFigure }
                        MagUi.Action {
                            objectName: "clearCompensation"
                            text: qsTr("清屏")
                            onClicked: root.clearPlots()
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: root._gap * 0.6
                        MagFilePicker {
                            Layout.fillWidth: true
                            model: root.savedFiles
                            locked: true
                            onRefreshRequested: root.refreshFiles()
                            currentIndex: root.savedFiles.findIndex(file => file.path === root.historyPath)
                            onActivated: (index) => {
                                if (index >= 0 && index < root.savedFiles.length) {
                                    root.historyColumn = -1
                                    root.historyPath = root.savedFiles[index].path
                                    root.loadHistory()
                                }
                            }
                        }
                        Text { text: qsTr("Y 轴"); color: root._muted; font.family: "Times New Roman"; font.pixelSize: 14 }
                        MagUi.Choice {
                            id: historyChannel
                            Layout.preferredWidth: root.width < 600 ? 90 : 160
                            // Column zero is already the time axis.
                            model: (root.historyData.headers || []).slice(1)
                            displayText: root.historyData.headers?.[root.historyColumn] || ""
                            font.family: "Times New Roman"
                            onActivated: (index) => { root.historyColumn = index + 1; root.loadHistory() }
                        }
                        MagUi.Check {
                            text: qsTr("去均值")
                            checked: root.historyRemoveMean
                            onClicked: { root.historyRemoveMean = checked; root.loadHistory() }
                        }
                        MagUi.Action {
                            text: qsTr("刷新")
                            onClicked: {
                                root.reloadHistory = true
                                root.refreshFiles()
                                root.hideResult = false
                            }
                        }
                    }
                    MagFigure {
                        id: historyFigure
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.max(217, (root.height - 300) / 2)
                        plot: root.hideHistory ? ({}) : root.historyData
                        sampleRate: root.activeController.sampleRate
                        clockLabels: timeMode.currentIndex === 1
                        Text {
                            anchors.centerIn: parent
                            visible: !historyFigure.ready && !root.hideHistory
                            text: historyQuery.busy || fileQuery.busy ? qsTr("读取中…") : root.historyData.error || qsTr("请选择数据文件")
                            color: root._muted
                            font.pixelSize: 15
                        }
                    }
                }

                Card {
                    RowLayout {
                        Layout.fillWidth: true
                        SectionTitle { text: qsTr("补偿对比") }
                        Item { Layout.fillWidth: true }
                        MagUi.Check { id: meanToggle; text: qsTr("去均值"); checked: true }
                        MagUi.Check { id: turnToggle; text: qsTr("转弯阴影"); checked: true }
                        FigureSaveButton { figure: resultFigure }
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: !!root.activeController.errorString || (!root.hideResult && skipped > 0)
                        readonly property string output: root.activeController.outputPath
                        readonly property int skipped: root.activeController.metrics.skippedRows ?? 0
                        text: root.activeController.errorString || (output ? output.split("/").pop()
                              + (skipped ? qsTr("  ·  跳过 %1 行").arg(skipped) : "") : "")
                        textFormat: Text.PlainText
                        color: root.activeController.errorString ? "#C53030" : root._muted
                        elide: Text.ElideMiddle
                        HoverHandler { id: pathHover }
                        ToolTip.visible: pathHover.hovered
                        ToolTip.text: root.activeController.errorString || output
                        font.pixelSize: 13
                    }
                    Text {
                        readonly property var stats: root.activeController.metrics
                        Layout.fillWidth: true
                        visible: !root.hideResult && stats.correctedRmse !== undefined
                        text: qsTr("RMSE  %1 → %2 nT    改善 %3%")
                                .arg(Number(stats.rawRmse).toFixed(2))
                                .arg(Number(stats.correctedRmse).toFixed(2))
                                .arg(Number(stats.improvement).toFixed(1))
                        color: root._ink
                        font.family: "Times New Roman"
                        font.pixelSize: 15
                        wrapMode: Text.Wrap
                    }
                    MagFigure {
                        id: resultFigure
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.max(217, (root.height - 300) / 2)
                        plot: root.hideResult ? ({}) : root.activeController.figure
                        clockLabels: timeMode.currentIndex === 1
                        showTurns: turnToggle.checked
                        centered: meanToggle.checked
                        Text {
                            anchors.centerIn: parent
                            visible: !resultFigure.ready && !root.hideResult
                            text: qsTr("等待补偿结果")
                            color: root._muted
                            font.pixelSize: 15
                        }
                    }
                }
            }
        }
    }
}
