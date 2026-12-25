pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import QtQuick3D as Three
import QGC
import QGroundControl.Controls

Rectangle {
    id: root
    color: "#F4F8FA"

    readonly property var library: MagTargetLibrary
    readonly property var types: [qsTr("水下移动"), qsTr("水面船舶"), qsTr("固定目标")]
    readonly property var keys: ["underwater", "surface", "fixed"]
    property url sourceFile
    property string selectedId: ""
    property string notice: ""
    property bool failed: false
    readonly property bool importing: sourceFile.toString().length > 0
    readonly property var current: library.models.find(m => m.id === selectedId)
    readonly property bool cadFile: /\.(stl|sldprt|sldasm)$/i.test(sourceFile.toString())
    readonly property bool narrow: width < 770
    readonly property string fileName: decodeURIComponent(sourceFile.toString().split("/").pop() || "")

    function edit(id) {
        selectedId = id
        sourceFile = ""
        titleField.text = current?.title || ""
        notice = ""
    }
    function beginImport(file) {
        root.selectedId = ""
        root.sourceFile = file
        root.notice = ""
        titleField.text = root.fileName.replace(/\.[^.]+$/, "").slice(0, 40)
        lengthField.clear()
        up.currentIndex = /\.(sldprt|sldasm)$/i.test(root.fileName) ? 1 : 0
        axis.currentIndex = 0
        typeBox.currentIndex = 0
        titleField.forceActiveFocus()
    }
    function save() {
        if (library.busy || !titleField.text.trim()) return
        if (importing) {
            if (lengthField.text.trim() && (!lengthField.acceptableInput || Number(lengthField.text) <= 0)) {
                failed = true
                notice = qsTr("最长边应为 0.001 至 5000 米")
                return
            }
            notice = ""
            library.importFile(sourceFile, titleField.text, keys[typeBox.currentIndex],
                               Number(lengthField.text), [0, 90, 180, -90][axis.currentIndex], 2 - up.currentIndex)
        } else if (current) {
            const error = library.renameModel(selectedId, titleField.text)
            failed = !!error
            notice = error || qsTr("已改名")
            if (!error) { filter.clear(); titleField.text = current.title }
        }
    }
    Component.onCompleted: if (library.models.length) edit(library.models[0].id)
    Connections {
        target: root.library
        function onCompleted(id, error) {
            if (id) { filter.clear(); root.edit(id) }
            root.failed = !!error
            root.notice = error || qsTr("已导入")
        }
    }
    FileDialog {
        id: picker
        title: qsTr("导入三维模型")
        nameFilters: [qsTr("三维模型 (*.stl *.STL *.blend *.obj *.glb *.gltf *.fbx *.ply *.SLDPRT *.SLDASM *.sldprt *.sldasm)"),
                      qsTr("所有文件 (*)")]
        onAccepted: root.beginImport(selectedFile)
    }

    Popup {
        id: removeDialog
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(374, Math.max(0, (parent?.width ?? 398) - 24))
        padding: 20
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        background: Rectangle { color: "#FFFFFF"; radius: 15; border.color: "#DCE6ED" }
        Overlay.modal: Rectangle { color: "#49314A60" }

        property string modelId: ""
        property string modelTitle: ""
        property string errorText: ""

        function ask(model) {
            // Snapshot the ID before the filtered list can recycle this row.
            modelId = model.id
            modelTitle = model.title
            errorText = ""
            open()
        }
        function removeEntry() {
            const rows = entries.model
            const i = rows.findIndex(m => m.id === modelId)
            const nextId = rows[i + 1]?.id || rows[i - 1]?.id || ""
            errorText = root.library.removeModel(modelId)
            if (errorText) return
            if (root.selectedId === modelId) root.edit(nextId)
            close()
        }
        onOpened: cancelButton.forceActiveFocus()
        contentItem: ColumnLayout {
            spacing: 10
            MagUi.Heading { text: qsTr("删除模型？") }
            Text {
                Layout.fillWidth: true
                text: removeDialog.modelTitle
                textFormat: Text.PlainText
                color: "#173850"
                font.pixelSize: 16
                wrapMode: Text.WrapAnywhere
                maximumLineCount: 3
                elide: Text.ElideMiddle
            }
            MagUi.Caption { text: qsTr("仅删除库内副本，保留源文件") }
            Text {
                Layout.fillWidth: true
                visible: !!text
                text: removeDialog.errorText
                color: "#BA3046"
                font.pixelSize: 14
                wrapMode: Text.Wrap
            }
            RowLayout {
                Layout.topMargin: 6
                Layout.alignment: Qt.AlignRight
                spacing: 8
                MagUi.Action {
                    id: cancelButton
                    text: qsTr("取消")
                    onClicked: removeDialog.close()
                }
                MagUi.Action {
                    text: qsTr("删除")
                    danger: true
                    enabled: !root.library.busy
                    onClicked: removeDialog.removeEntry()
                }
            }
        }
    }

    Component {
        id: preview
        Rectangle {
            id: viewport
            objectName: "modelViewport"
            radius: 10
            clip: true
            gradient: Gradient {
                GradientStop { position: 0; color: "#F4F9FB" }
                GradientStop { position: 1; color: "#DCECEF" }
            }
            readonly property string modelId: root.current?.id || ""
            property real azimuth: -36
            property real elevation: 23
            property real zoom: 1
            function resetView() {
                azimuth = -36
                elevation = 23
                zoom = 1
            }
            function loadSelection() {
                resetView()
                mesh.load(root.library, modelId)
            }
            Component.onCompleted: loadSelection()
            Connections {
                target: viewport
                function onModelIdChanged() { viewport.loadSelection() }
            }
            MagTargetGeometry { id: mesh }
            readonly property bool software: GraphicsInfo.api === GraphicsInfo.Software
            Loader {
                anchors.fill: parent
                active: viewport.software
                sourceComponent: MagSoftwarePreview {
                    id: fallback
                    angles: Qt.vector3d(viewport.elevation, viewport.azimuth, root.current?.bow || 0)
                    zoom: viewport.zoom
                    Component.onCompleted: useMesh(mesh)
                    Connections {
                        target: mesh
                        function onStatusChanged() { fallback.useMesh(mesh) }
                    }
                }
            }
            Loader {
                anchors.fill: parent
                active: !viewport.software
                sourceComponent: Three.View3D {
                    environment: Three.SceneEnvironment {
                        backgroundMode: Three.SceneEnvironment.Transparent
                        antialiasingMode: Three.SceneEnvironment.MSAA
                        antialiasingQuality: Three.SceneEnvironment.Medium
                    }
                    camera: lens
                    Three.OrthographicCamera {
                        id: lens
                        z: 250
                        clipNear: 1
                        clipFar: 500
                        horizontalMagnification: Math.max(1, Math.min(viewport.width, viewport.height)) * viewport.zoom / 118
                        verticalMagnification: horizontalMagnification
                    }
                    Three.DirectionalLight {
                        eulerRotation: Qt.vector3d(-40, -35, 0)
                        ambientColor: "#767F88"
                        brightness: 1.15
                    }
                    Three.DirectionalLight {
                        eulerRotation: Qt.vector3d(12, 145, 0)
                        color: "#DAEFFB"
                        brightness: 0.68
                    }
                    Three.Node {
                        eulerRotation.x: viewport.elevation
                        Three.Node {
                            eulerRotation.y: viewport.azimuth
                            Three.Node {
                                eulerRotation.x: -90
                                Three.Model {
                                    visible: mesh.ready
                                    eulerRotation.z: root.current?.bow || 0
                                    geometry: mesh
                                    materials: Three.PrincipledMaterial {
                                        vertexColorsEnabled: true
                                        cullMode: Three.Material.NoCulling
                                        roughness: 0.67
                                        metalness: 0.08
                                    }
                                }
                            }
                        }
                    }
                }
            }
            BusyIndicator { anchors.centerIn: parent; visible: running; running: mesh.busy }
            Text {
                anchors.centerIn: parent
                visible: !mesh.busy && !mesh.ready
                text: qsTr("预览不可用")
                color: "#536D82"
                font.pixelSize: 15
            }
            MouseArea {
                anchors.fill: parent
                enabled: mesh.ready
                preventStealing: true
                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                property point previous
                onPressed: mouse => previous = Qt.point(mouse.x, mouse.y)
                onPositionChanged: mouse => {
                    if (!pressed) return
                    viewport.azimuth += (mouse.x - previous.x) * 0.55
                    viewport.elevation = Math.max(-90, Math.min(90, viewport.elevation + (mouse.y - previous.y) * 0.55))
                    previous = Qt.point(mouse.x, mouse.y)
                }
                onWheel: wheel => {
                    const dy = wheel.pixelDelta.y || wheel.angleDelta.y * 0.25
                    viewport.zoom = Math.max(0.4, Math.min(5, viewport.zoom * Math.exp(dy / 230)))
                    wheel.accepted = true
                }
                onDoubleClicked: viewport.resetView()
            }
            ToolButton {
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 9
                width: 32
                height: width
                visible: mesh.ready
                Accessible.name: qsTr("重置视角")
                ToolTip.visible: hovered
                ToolTip.delay: 600
                ToolTip.text: Accessible.name
                background: Rectangle { color: parent.hovered ? "#FFFFFF" : "#C9FFFFFF"; radius: 8 }
                contentItem: Text {
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: "↺"
                    color: "#087B7B"
                    font.pixelSize: 22
                }
            }
        }
    }

    ScrollView {
        id: page
        anchors.fill: parent
        clip: true
        contentWidth: availableWidth
        contentHeight: content.implicitHeight + 56
        ColumnLayout {
            id: content
            x: (page.availableWidth - width) / 2
            y: 24
            width: Math.min(1010, page.availableWidth - 36)
            spacing: 16
            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: qsTr("三维模型库")
                    color: "#112F43"
                    font.pixelSize: 22
                    font.weight: Font.DemiBold
                }
                MagUi.Caption { text: String(root.library.models.length) }
                Item { Layout.fillWidth: true }
                MagUi.Action {
                    primary: true
                    text: qsTr("＋  导入模型")
                    enabled: !root.library.busy
                    onClicked: picker.open()
                }
            }
            GridLayout {
                Layout.fillWidth: true
                columns: root.narrow ? 1 : 2
                columnSpacing: 14
                rowSpacing: 14
                MagUi.Card {
                    visible: !root.narrow || !root.importing
                    Layout.preferredWidth: 450
                    RowLayout {
                        Layout.fillWidth: true
                        MagUi.Heading { text: qsTr("我的模型") }
                        Item { Layout.fillWidth: true }
                        TextField {
                            id: filter
                            Layout.preferredWidth: Math.min(185, content.width * 0.35)
                            implicitHeight: 32
                            color: "#18384B"
                            placeholderTextColor: "#72879B"
                            placeholderText: qsTr("搜索模型")
                            font.pixelSize: 14
                            background: Rectangle { radius: 7; color: "#F0F5F8" }
                        }
                    }
                    ListView {
                        id: entries
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.narrow ? 155 : Math.min(500, Math.max(310, root.height - 220))
                        model: root.library.models.filter(m => m.title.toLowerCase().includes(filter.text.trim().toLowerCase()))
                        clip: true
                        spacing: 4
                        reuseItems: true
                        ScrollBar.vertical: ScrollBar {}
                        delegate: ItemDelegate {
                            id: entry
                            required property var modelData
                            width: entries.width - 8
                            height: 62
                            enabled: !root.library.busy
                            highlighted: root.selectedId === modelData.id
                            onClicked: root.edit(modelData.id)
                            background: Rectangle {
                                radius: 9
                                color: entry.highlighted ? "#E2F4F1" : entry.hovered ? "#F2F7FA" : "transparent"
                            }
                            contentItem: RowLayout {
                                spacing: 10
                                Image {
                                    source: "qrc:/maglab/Images/TargetModel.svg"
                                    sourceSize: Qt.size(24, 24)
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 3
                                    Text {
                                        Layout.fillWidth: true
                                        text: entry.modelData.title
                                        textFormat: Text.PlainText
                                        elide: Text.ElideMiddle
                                        font.pixelSize: 15
                                        font.weight: Font.DemiBold
                                        color: "#173850"
                                    }
                                    MagUi.Caption {
                                        text: root.types[root.keys.indexOf(entry.modelData.category)] + "   ·   "
                                              + Number(entry.modelData.length.toFixed(3)) + " m"
                                    }
                                }
                                MagUi.Caption { text: entry.modelData.format }
                                MagUi.TrashButton {
                                    Accessible.name: qsTr("删除模型")
                                    onClicked: removeDialog.ask(entry.modelData)
                                }
                            }
                        }
                        MagUi.Caption {
                            anchors.centerIn: parent
                            visible: !entries.count
                            text: root.library.models.length ? qsTr("无匹配模型") : qsTr("暂无模型")
                        }
                    }
                }
                MagUi.Card {
                    Layout.preferredWidth: 400
                    enabled: !root.library.busy
                    RowLayout {
                        Layout.fillWidth: true
                        MagUi.Heading { text: root.importing ? qsTr("新模型") : root.current ? qsTr("模型预览") : qsTr("模型信息") }
                        MagUi.Caption {
                            visible: !root.importing && !!root.current
                            text: root.current ? root.current.format + "  ·  " + root.current.faces.toLocaleString() + qsTr(" 面") : ""
                        }
                    }
                    ColumnLayout {
                        visible: !root.importing && !root.current
                        Layout.fillWidth: true
                        spacing: 14
                        Item { Layout.preferredHeight: 22 }
                        Image {
                            Layout.alignment: Qt.AlignHCenter
                            source: "qrc:/maglab/Images/TargetModel.svg"
                            sourceSize: Qt.size(60,60)
                            opacity: 0.76
                        }
                        MagUi.Caption { Layout.alignment: Qt.AlignHCenter; text: "STL   ·   Blender   ·   SOLIDWORKS" }
                        Item { Layout.preferredHeight: 22 }
                    }
                    ColumnLayout {
                        visible: root.importing || !!root.current
                        Layout.fillWidth: true
                        spacing: 11
                        MagUi.Caption {
                            Layout.fillWidth: true
                            visible: root.importing
                            text: root.fileName
                            elide: Text.ElideMiddle
                            textFormat: Text.PlainText
                        }
                        Loader {
                            Layout.fillWidth: true
                            Layout.preferredHeight: root.narrow ? 215 : Math.max(185, entries.height - 115)
                            visible: active
                            active: root.visible && !!root.current && !root.importing
                            sourceComponent: preview
                        }
                        MagUi.FieldLabel { text: qsTr("名称") }
                        TextField {
                            id: titleField
                            Layout.fillWidth: true
                            maximumLength: 40
                            font.pixelSize: 15
                            implicitHeight: 38
                            color: "#173850"
                            onAccepted: root.save()
                            background: Rectangle { color: "#F6F9FB"; border.color: titleField.activeFocus ? "#07827F" : "#DCE6EB"; radius: 7 }
                        }
                        GridLayout {
                            visible: root.importing
                            Layout.fillWidth: true
                            columns: 2
                            rowSpacing: 10
                            columnSpacing: 16
                            MagUi.FieldLabel { text: qsTr("类型") }
                            MagUi.Choice { id: typeBox; Layout.fillWidth: true; model: root.types }
                            MagUi.FieldLabel { text: qsTr("向上轴"); visible: root.cadFile }
                            MagUi.Choice {
                                id: up
                                visible: root.cadFile
                                Layout.fillWidth: true
                                model: ["+Z", "+Y", "+X"]
                            }
                            MagUi.FieldLabel { text: qsTr("模型前向") }
                            MagUi.Choice {
                                id: axis
                                Layout.fillWidth: true
                                model: up.currentIndex === 1 ? ["−Z", "+X", "+Z", "−X"] :
                                       up.currentIndex === 2 ? ["+Y", "−Z", "−Y", "+Z"] : ["+Y", "+X", "−Y", "−X"]
                            }
                            MagUi.FieldLabel { text: qsTr("最长边 (m)") }
                            TextField {
                                id: lengthField
                                Layout.fillWidth: true
                                implicitHeight: 35
                                font.pixelSize: 14
                                color: "#173850"
                                placeholderTextColor: "#60788B"
                                placeholderText: root.cadFile ? qsTr("自动 · 源单位 mm") : qsTr("自动 · 原尺寸")
                                validator: DoubleValidator { bottom: 0.001; top: 5000; decimals: 4; locale: "C"; notation: DoubleValidator.StandardNotation }
                                background: Rectangle { color: "#F6F9FB"; border.color: "#DCE6EB"; radius: 7 }
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            BusyIndicator { running: root.library.busy; visible: running; Layout.preferredWidth: 26; Layout.preferredHeight: 26 }
                            Item { Layout.fillWidth: true }
                            MagUi.Action {
                                visible: root.importing
                                text: qsTr("取消")
                                flatStyle: true
                                onClicked: root.edit(root.library.models[0]?.id || "")
                            }
                            MagUi.Action {
                                primary: true
                                text: root.library.busy ? qsTr("导入中") : root.importing ? qsTr("导入") : qsTr("保存名称")
                                enabled: !!titleField.text.trim() && (root.importing || titleField.text.trim() !== root.current?.title)
                                onClicked: root.save()
                            }
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: !!text
                        text: root.notice
                        color: root.failed ? "#AD442A" : "#087B74"
                        font.pixelSize: 14
                        wrapMode: Text.Wrap
                    }
                }
            }
        }
    }
}
