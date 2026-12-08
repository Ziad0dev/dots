pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import "../modules"

// Component registry for all 18 bar widget groups (G1..G18).
Item {
    id: reg
    required property QtObject root
    required property ShellScreen screen
    required property QtObject island
    required property ListModel centerModel

    visible: false
    width: 0; height: 0

    Component { id: compLauncher;  LauncherWidget  { root: reg.root; gid: "G1" } }
    Component { id: compWorkspace; WorkspaceWidget { root: reg.root; gid: "G2" } }
    Component {
        id: compStatus                                   // G3: files · language · tray · notif
        Item {
            visible: implicitWidth > 0.5
            implicitWidth: reg.root.modStatus ? Math.round(statusRow.implicitWidth) + 10 : 0
            implicitHeight: 28
            opacity: reg.root.modStatus ? 1 : 0
            Behavior on implicitWidth { Anim { kind: "size"; ms: 250 } }
            Behavior on opacity { Anim { kind: "effects"; ms: 140 } }
            Rectangle {
                anchors.centerIn: parent
                width: parent.implicitWidth; height: reg.root.pillH; radius: reg.root.pillRadius
                color: reg.root.widgetFillColor("G3")
                border.color: reg.root.widgetBorderColor("G3")
                border.width: reg.root.widgetBorderWidth("G3")
                PillShadow { theme: reg.root }
            }
            Row {
                id: statusRow
                anchors.verticalCenter: parent.verticalCenter
                x: Math.round((parent.width - width) / 2)
                spacing: 4
                FilesWidget    { root: reg.root; anchors.verticalCenter: parent.verticalCenter }
                LanguageWidget { root: reg.root; anchors.verticalCenter: parent.verticalCenter }
                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    TrayWidget         { root: reg.root; anchors.verticalCenter: parent.verticalCenter }
                    NotificationWidget { root: reg.root; anchors.verticalCenter: parent.verticalCenter }
                }
            }
        }
    }
    Component { id: compMem;        MemoryWidget         { root: reg.root; gid: "G4" } }
    Component { id: compCpu;        CpuWidget            { root: reg.root; gid: "G5" } }
    Component { id: compVol;        AudioWidget          { root: reg.root; gid: "G6" } }
    Component { id: compAi;         AiWidget             { root: reg.root; gid: "G7" } }
    Component {
        id: compCenter
        BarCenterGroup {
            root: reg.root
            screen: reg.screen
            island: reg.island
            centerModel: reg.centerModel
        }
    }
    Component { id: compMpris;      MprisWidget          { root: reg.root; gid: "G9" } }
    Component {
        id: compQuick
        BarQuickGroup { root: reg.root; screen: reg.screen }
    }
    Component { id: compNetwork;    NetworkWidget        { root: reg.root; gid: "G11" } }
    Component { id: compGpu;        GpuWidget            { root: reg.root; gid: "G12" } }
    Component { id: compMounts;     MountsWidget         { root: reg.root; gid: "G13" } }
    Component { id: compPower;      PowerProfileWidget   { root: reg.root; gid: "G14" } }
    Component { id: compBluetooth;  BluetoothWidget      { root: reg.root; gid: "G15" } }
    Component { id: compCpuTemp;    CpuTemperatureWidget { root: reg.root; gid: "G16" } }
    Component { id: compStorage;    StorageWidget        { root: reg.root; gid: "G17" } }
    Component { id: compGithub;     GithubWidget         { root: reg.root; gid: "G18" } }

    readonly property variant registry: ({
        "G1": compLauncher, "G2": compWorkspace, "G3": compStatus,
        "G4": compMem, "G5": compCpu, "G6": compVol, "G7": compAi,
        "G8": compCenter,
        "G9": compMpris, "G10": compQuick, "G11": compNetwork,
        "G12": compGpu, "G13": compMounts, "G14": compPower, "G15": compBluetooth,
        "G16": compCpuTemp, "G17": compStorage, "G18": compGithub
    })
}
