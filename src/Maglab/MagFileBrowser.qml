pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QGC

ColumnLayout {
    id: root
    property var files: indexQuery && indexedDays.length && indexRevision ? indexQuery.page(mode, selectedDay) : []
    // Storage uses the worker index. Compact pickers keep their existing array model.
    property var indexQuery: null
    property var dateIndex: ({})
    property int indexRevision: 0
    property bool latest: true
    readonly property var indexedDays: dateIndex[String(mode)] || []
    readonly property string selectedDay: indexQuery && latest ? (indexedDays[0] || "") : day
    function showIndex(days, partial) {
        dateIndex = days
        if (!partial && !indexedDays.length && !locked) {
            const fallback = [MagSurveySettings.mode, 0, 1, 2, -1].find(m => days[String(m)]?.length)
            if (fallback !== undefined) mode = fallback
        }
        if (!partial && day && !indexedDays.includes(day)) { day = ""; latest = true; task = "" }
        // A refresh can replace rows without changing a single date or mode.
        ++indexRevision
    }
    property string selectedPath: ""
    property string renamedPath: ""
    property bool locked: false
    property bool images: false
    property bool allowTrash: false
    signal trashRequested(string path)
    property int mode: MagSurveySettings.mode
    property string day: ""
    property string task: ""
    property string kind: ""
    readonly property bool unclassified: indexQuery ? !!dateIndex["-1"] : files.some(f => f.mode < 0)
    readonly property var byMode: indexQuery ? files : files.filter(f => f.mode === mode).sort((a,b) =>
        b.day.localeCompare(a.day) || (b.taskTime || b.task).localeCompare(a.taskTime || a.task) || b.modified.localeCompare(a.modified))
    readonly property var days: [qsTr("全部日期")].concat(indexQuery ? Array.from(indexedDays) : Array.from(new Set(byMode.map(f => f.day))).sort().reverse())
    readonly property var byDay: indexQuery ? files : day ? byMode.filter(f => f.day === day) : byMode
    readonly property var tasks: [qsTr("全部任务")].concat(Array.from(new Set(byDay.map(f => f.task))))
    readonly property string needle: search.text.trim().toLowerCase()
    readonly property var results: byDay.filter(f => (!task || f.task === task) && (!kind || kind === f.kind)
            && (!needle || (f.path + " " + f.task + " " + f.day).toLowerCase().includes(needle)))
    signal picked(var file)
    spacing: 9

    MagSurveyNamePopup {
        id: renamePopup
        property bool filtered: false
    }
    Connections {
        target: MagLabPaths
        function onSurveyFileRenamed(oldPath, newPath) {
            if (renamePopup.filePath !== oldPath) return
            // All pickers refresh their own models. Keep the edited row in view
            // without activating it as the training file, target or new map.
            root.renamedPath = newPath
            Qt.callLater(root.revealFile)
        }
    }
    function revealFile() {
        const path = renamedPath
        if (!path) return
        const file = files.find(f => f.path === path)
        if (!file) return
        renamedPath = ""
        if (renamePopup.filtered) task = file.task
        if (needle && !results.some(f => f.path === path)) search.clear()
        const index = results.findIndex(f => f.path === path)
        if (index >= 0) list.positionViewAtIndex(index, ListView.Contain)
    }

    function reset(preferredMode) {
        renamedPath = ""
        day = ""
        latest = true
        task = ""
        kind = ""
        search.clear()
        mode = preferredMode
        if (!indexQuery && !locked && files.length && !files.some(f => f.mode === mode)) mode = files[0].mode
    }
    onFilesChanged: {
        if (renamedPath) Qt.callLater(root.revealFile)
        if (!indexQuery && day && !files.some(f => f.mode === mode && f.day === day)) { day = ""; task = "" }
        if (!renamedPath && task && !files.some(f => f.mode === mode && (!day || f.day === day) && f.task === task)) task = ""
    }
    function displayName(file) {
        if (!images) return file.name
        const suffix = file.name.match(/_(map|overlay)_([a-f0-9-]{12,})\./i)
        if (!suffix) return file.name
        return label(file) + "  " + file.modified.slice(11) + "  ·  " + suffix[2].slice(0, 8)
    }
    function label(file) {
        switch (file.kind) {
        case "photos": return qsTr("照片")
        case "magmap": return qsTr("磁图")
        case "photo-overlays": return qsTr("叠加")
        case "raw": return qsTr("原始")
        default: return file.kind
        }
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: 5
        Repeater {
            model: [qsTr("标量"), qsTr("矢量"), qsTr("仿真"), qsTr("未分类")]
            MagUi.Action {
                required property int index
                required property string modelData
                readonly property int value: index === 3 ? -1 : index
                visible: root.locked ? root.mode === value : (index < 2 || (index === 2 ? (root.indexQuery ? !!root.dateIndex["2"] : root.files.some(f => f.mode === 2)) : root.unclassified))
                text: modelData
                primary: root.mode === value
                horizontalPadding: 10
                onClicked: { root.mode = value; root.latest = true; root.day = ""; root.task = ""; root.kind = "" }
            }
        }
        Item { Layout.fillWidth: true }
        BusyIndicator {
            running: !!root.indexQuery?.busy
            visible: running
            Layout.preferredWidth: 20
            Layout.preferredHeight: 20
        }
        MagUi.Caption { text: qsTr("%1 项").arg(root.results.length) }
        MagUi.Action { text: qsTr("重置"); flatStyle: true; onClicked: root.reset(root.mode) }
    }
    GridLayout {
        Layout.fillWidth: true
        columns: root.width < 630 ? 2 : (root.images ? 3 : 4)
        columnSpacing: 7
        rowSpacing: 7
        MagUi.Choice {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            model: root.days
            currentIndex: Math.max(0, root.days.indexOf(root.selectedDay))
            onActivated: i => { root.day = i ? root.days[i] : ""; root.latest = false; root.task = "" }
        }
        MagUi.Choice {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            model: root.tasks
            currentIndex: Math.max(0, root.tasks.indexOf(root.task))
            onActivated: i => root.task = i ? root.tasks[i] : ""
        }
        MagUi.Choice {
            visible: !root.images
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            readonly property var kinds: ["", "raw", "AMC", "ITL-ACNN"]
            model: [qsTr("全部数据"), qsTr("原始数据"), "AMC", "ITL-ACNN"]
            currentIndex: kinds.indexOf(root.kind)
            onActivated: i => root.kind = kinds[i]
        }
        TextField {
            id: search
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.preferredWidth: 190
            Layout.preferredHeight: 35
            Layout.columnSpan: root.images && root.width < 630 ? 2 : 1
            color: "#18344D"
            placeholderTextColor: "#648096"
            placeholderText: qsTr("搜索文件名或路径")
            font.pixelSize: 14
            leftPadding: 10
            background: Rectangle { color: "#F7FAFC"; radius: 6; border.color: search.activeFocus ? "#087B7B" : "#DCE5ED" }
        }
    }
    ListView {
        id: list
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        reuseItems: true
        model: root.results
        ScrollBar.vertical: ScrollBar {}
        delegate: ItemDelegate {
            id: entry
            required property var modelData
            width: list.width - 9
            height: root.images ? 74 : 62
            leftPadding: 9
            rightPadding: 9
            hoverEnabled: true
            highlighted: modelData.path === root.selectedPath
            onClicked: root.picked(modelData)
            ToolTip.visible: hovered && !pressed && !trash.hovered
            ToolTip.delay: 700
            ToolTip.text: modelData.path
            background: Rectangle {
                radius: 6
                color: entry.highlighted ? "#DEF4F1" : entry.hovered ? "#EFF7FA" : "#FFFFFF"
            }
            contentItem: RowLayout {
                spacing: 10
                Image {
                    visible: root.images
                    Layout.preferredWidth: 76
                    Layout.preferredHeight: 50
                    fillMode: Image.PreserveAspectFit
                    sourceSize.width: 152
                    asynchronous: true
                    source: root.images && ["photos", "magmap", "photo-overlays"].includes(entry.modelData.kind) ? entry.modelData.url : ""
                }
                Rectangle {
                    visible: !root.images
                    Layout.preferredWidth: 66
                    Layout.preferredHeight: 26
                    radius: 6
                    color: entry.modelData.kind === "raw" ? "#E8F0FB" : "#DAF1EC"
                    Text {
                        anchors.centerIn: parent
                        text: root.label(entry.modelData)
                        color: entry.modelData.kind === "raw" ? "#325F96" : "#086E65"
                        font.pixelSize: 12
                        font.bold: true
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Text {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: root.displayName(entry.modelData)
                        color: "#132F49"
                        font.pixelSize: 14
                        font.weight: Font.DemiBold
                        elide: Text.ElideMiddle
                    }
                    Text {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: entry.modelData.day + "   ·   "
                              + (entry.modelData.kind === "raw" ? (entry.modelData.taskTime || entry.modelData.task) : entry.modelData.task)
                              + "   ·   " + entry.modelData.size
                        color: "#537089"
                        font.pixelSize: 12
                        elide: Text.ElideRight
                    }
                }
                MagUi.Caption { visible: list.width > 540; text: entry.modelData.modified }
                MagUi.Action {
                    visible: !root.images
                    flatStyle: true
                    text: qsTr("改名")
                    horizontalPadding: 8
                    onClicked: {
                        renamePopup.filtered = !!root.task
                        renamePopup.edit(entry.modelData.path)
                    }
                }
                MagUi.TrashButton {
                    id: trash
                    visible: root.allowTrash
                    onClicked: root.trashRequested(entry.modelData.path)
                }
                Text { text: entry.highlighted ? "✓" : "›"; color: "#087B7B"; font.pixelSize: 19 }
            }
        }
        MagUi.Caption {
            anchors.centerIn: parent
            visible: list.count === 0 && !root.indexQuery?.busy
            text: qsTr("没有匹配的文件")
        }
    }
}
