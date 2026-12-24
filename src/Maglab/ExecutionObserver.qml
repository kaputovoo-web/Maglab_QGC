import QtQuick
import QGC

Item {
    // Keep the archive singleton alive independently of whether its settings page is open.
    readonly property var archive: MissionArchiveManager

    MagSurveyNamePopup { id: receipt; justSaved: true }
    Connections {
        target: MagLabPaths
        function onSurveySaved(path, prefix) { receipt.edit(path, prefix) }
        function onSurveyRecordingStarted() { receipt.close() }
        function onSurveyFileRenamed(oldPath, newPath) {
            if (receipt.filePath === oldPath) receipt.close()
        }
    }
}
