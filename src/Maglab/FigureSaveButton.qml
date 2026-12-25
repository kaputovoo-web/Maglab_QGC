pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs as Dialogs
import QGC

MagUi.Action {
    id: control
    required property MagFigure figure
    property string message: ""
    enabled: figure.ready && !figure.saving
    text: figure.saving ? qsTr("保存中…") : qsTr("保存图像")
    onClicked: dialog.open()
    ToolTip.visible: feedback.running
    ToolTip.text: message
    Timer { id: feedback; interval: 2600 }
    Connections {
        target: control.figure
        function onSaved(error) {
            control.message = error || qsTr("已保存")
            feedback.restart()
        }
    }
    Dialogs.FileDialog {
        id: dialog
        title: qsTr("保存图像")
        fileMode: Dialogs.FileDialog.SaveFile
        nameFilters: ["PNG (*.png)"]
        defaultSuffix: "png"
        onAccepted: control.figure.savePng(selectedFile)
    }
}
