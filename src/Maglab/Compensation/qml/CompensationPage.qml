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
        function onOutputPathChanged() {
            const controller = root.activeController
            if (root.twinMode && controller.outputPath) {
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
    property var scalarFiles: []
    property var vectorFiles: []
    property var savedFiles: []
    property string historyPath: ""
    property var historyData: ({})
    property int historyColumn: 1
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
        return files[Math.min(Math.max(0, index), files.length - 1)].path
    }
    function refreshFiles() {
        scalarFiles = MagLabPaths.surveyFilesForMode(0)
        vectorFiles = MagLabPaths.surveyFilesForMode(1)
        savedFiles = compensationMode === 1 ? vectorFiles : scalarFiles
        if (!pathInFiles(savedFiles, historyPath))
            historyPath = firstFile(savedFiles, 0)
        if (compensationMode === 0) {
            if (!pathInFiles(scalarFiles, compensation.trainingPath))
                compensation.trainingPath = firstFile(scalarFiles, compTrainingIndex)
            if (!pathInFiles(scalarFiles, compensation.targetPath))
                compensation.targetPath = firstFile(scalarFiles, compTargetIndex)
        } else {
            if (!pathInFiles(vectorFiles, itlacnn.trainingPath))
                itlacnn.trainingPath = firstFile(vectorFiles, itlTrainingIndex)
            if (!pathInFiles(vectorFiles, itlacnn.targetPath))
                itlacnn.targetPath = firstFile(vectorFiles, itlTargetIndex)
        }
    }
    function resetMode() {
        hideResult = true
        historyColumn = 1
        compTrainingIndex = 0
        compTargetIndex = 0
        itlTrainingIndex = 0
        itlTargetIndex = 0
        historyPath = ""
        compensation.trainingPath = ""
        compensation.targetPath = ""
        itlacnn.trainingPath = ""
        itlacnn.targetPath = ""
        refreshFiles()
        loadHistory()
    }
    function loadHistory() {
        if (historyPath !== "") historyData = sensor.surveyFileSeries(historyPath, historyColumn, historyRemoveMean)
        else historyData = ({})
        hideHistory = false
    }
    Component.onCompleted: { refreshFiles(); loadHistory() }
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
                                    root.historyPath = root.savedFiles[index].path
                                    root.loadHistory()
                                }
                            }
                        }
                        Text { text: qsTr("Y 轴"); color: root._muted; font.family: "Times New Roman"; font.pixelSize: 14 }
                        MagUi.Choice {
                            Layout.preferredWidth: root.width < 600 ? 90 : 160
                            // Column zero is already the time axis.
                            model: (root.historyData.headers || []).slice(1)
                            currentIndex: root.historyColumn - 1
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
                                root.refreshFiles()
                                root.loadHistory()
                                root.hideResult = false
                            }
                        }
                    }
                    MagPlot {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.max(176, (root.height - 280) / 2)
                        series: [{values: root.historyData.values || [], color: "#296EC7"}]
                        times: root.historyData.time || []
                        cleared: root.hideHistory
                        emptyText: root.historyData.error || qsTr("请选择数据文件")
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: !root.hideHistory && root.historyData.count > 0
                        text: qsTr("%1    %2 点    均值 %3")
                              .arg(root.historyPath.split("/").pop()).arg(root.historyData.count || 0).arg(Number(root.historyData.mean || 0).toFixed(2))
                        font.family: "Times New Roman"
                        color: root._muted; elide: Text.ElideMiddle
                        font.pixelSize: 13
                    }
                }

                Card {
                    RowLayout {
                        Layout.fillWidth: true
                        SectionTitle { text: qsTr("补偿对比") }
                        Item { Layout.fillWidth: true }
                        Text { text: qsTr("原始"); color: "#296EC7"; font.pixelSize: 14 }
                        Text {
                            text: root.compensationMode === 0 ? "AMC" : "ITL-ACNN"
                            font.family: "Times New Roman"
                            color: "#00877C"
                            font.pixelSize: 15
                        }
                        Text { text: "nT"; font.family: "Times New Roman"; color: root._muted; font.pixelSize: 14 }
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: text.length > 0
                        text: root.activeController.errorString || root.activeController.outputPath
                        color: root.activeController.errorString ? "#C53030" : root._muted
                        wrapMode: Text.WrapAnywhere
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
                    MagPlot {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.max(176, (root.height - 280) / 2)
                        series: [{values: root.activeController.rawSeries, color: "#296EC7"},
                                 {values: root.activeController.correctedSeries, color: "#00877C"}]
                        times: root.activeController.timeSeries
                        cleared: root.hideResult
                        emptyText: qsTr("等待补偿结果")
                    }
                }
            }
        }
    }
}
