import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import QGC
import QGroundControl
import QGroundControl.Controls

Rectangle {
    id: root
    color: "#F6F9FB"
    AttitudeAnglesController { id: attitude }
    SingletonTest { id: diagnostic }

    Flickable {
        anchors.fill: parent
        clip: true
        contentHeight: body.implicitHeight + 32
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar {}
        ColumnLayout {
            id: body
            width: Math.min(980, parent.width - 32)
            x: (parent.width - width) / 2
            y: 16
            spacing: 14
            MagUi.Card {
                RowLayout {
                    MagUi.Heading { text: qsTr("飞行姿态") }
                    MagUi.Caption {
                        text: attitude.activeVehicleAvailable ? qsTr("已连接 · 只读") : qsTr("未连接飞行器")
                        color: attitude.activeVehicleAvailable ? "#087B7B" : "#61778B"
                    }
                }
                RowLayout {
                    MagUi.Readout { label: qsTr("横滚"); value: attitude.activeVehicleAvailable ? attitude.rollText : "—" }
                    MagUi.Readout { label: qsTr("俯仰"); value: attitude.activeVehicleAvailable ? attitude.pitchText : "—" }
                    MagUi.Readout { label: qsTr("偏航"); value: attitude.activeVehicleAvailable ? attitude.yawText : "—" }
                }
            }
            MagUi.Card {
                MagUi.Heading { text: qsTr("卫星定位") }
                GridLayout {
                    columns: root.width > 460 ? 2 : 1
                    MagUi.Readout { label: qsTr("纬度"); value: attitude.activeVehicleAvailable && diagnostic.test1 || "—" }
                    MagUi.Readout { label: qsTr("经度"); value: attitude.activeVehicleAvailable && diagnostic.test2 || "—" }
                }
            }
            MagUi.Card {
                MagUi.Heading { text: qsTr("航磁接收") }
                GridLayout {
                    columns: root.width > 560 ? 3 : 1
                    MagUi.Readout { label: qsTr("连接"); value: SimpleTest.connectionState }
                    MagUi.Readout { label: qsTr("接收帧数"); value: String(SimpleTest.packetCount) }
                    MagUi.Readout { label: qsTr("有效采样"); value: String(SimpleTest.sampleCount); tone: "#087B7B" }
                }
                MagUi.Caption { visible: !!text; Layout.fillWidth: true; wrapMode: Text.Wrap; text: SimpleTest.errorString; color: "#BD3648" }
            }
        }
    }
}
