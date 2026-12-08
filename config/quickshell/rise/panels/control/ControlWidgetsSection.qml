pragma ComponentBehavior: Bound

import QtQuick
import "../.."
import "../../modules"

Column {
    id: sec
    required property Theme root
    property string colorGid: ""
    property bool compactOpen: false

    spacing: 8

    ListModel {
        id: widgetGidModel
        ListElement { gid: "G1"; name: "Launch" }
        ListElement { gid: "G2"; name: "Wrkspc" }
        ListElement { gid: "G3"; name: "Status" }
        ListElement { gid: "G8"; name: "Clock" }
        ListElement { gid: "G10"; name: "Quick" }
        ListElement { gid: "G4"; name: "Memory" }
        ListElement { gid: "G5"; name: "CPU" }
        ListElement { gid: "G6"; name: "Volume" }
        ListElement { gid: "G7"; name: "AI" }
        ListElement { gid: "G9"; name: "Media" }
        ListElement { gid: "G11"; name: "Netwrk" }
        ListElement { gid: "G12"; name: "GPU" }
        ListElement { gid: "G13"; name: "Mounts" }
        ListElement { gid: "G14"; name: "Power" }
        ListElement { gid: "G15"; name: "Bluetth" }
        ListElement { gid: "G16"; name: "Temp" }
        ListElement { gid: "G17"; name: "Disk" }
        ListElement { gid: "G18"; name: "GitHub" }
    }

    readonly property list<string> swatchOrder: [
        "inherit", "color01", "color02", "color03", "color04", "color05", "color06", "color07"
    ]

    function cycleTone(): void {
        const order = ["auto", "background", "foreground"]
        const i = order.indexOf(root.widgetTone(colorGid))
        root.setWidgetTone(colorGid, order[(i + 1) % order.length])
    }

    UiText {
        text: "WIDGETS"
        color: sec.root.sumiHi
        font.family: sec.root.mono
        font.pixelSize: 10
        font.letterSpacing: 1
    }

    Grid {
        width: parent.width
        columns: 2
        columnSpacing: 8
        rowSpacing: 8

        ControlTile { root: sec.root; width: sec.root.evenW((sec.width - 8) / 2); label: "Memory"; active: sec.root.modMemory; onActivated: sec.root.modMemory = !sec.root.modMemory }
        ControlTile { root: sec.root; width: sec.root.evenW((sec.width - 8) / 2); label: "Brightness"; visible: sec.root.hasBacklight; active: sec.root.modBrightness; onActivated: sec.root.modBrightness = !sec.root.modBrightness }
        ControlTile { root: sec.root; width: sec.root.evenW((sec.width - 8) / 2); label: "AI usage"; active: sec.root.modAi; onActivated: sec.root.modAi = !sec.root.modAi }
        ControlTile { root: sec.root; width: sec.root.evenW((sec.width - 8) / 2); label: "GitHub"; active: sec.root.modGithub; onActivated: sec.root.modGithub = !sec.root.modGithub }
        ControlTile { root: sec.root; width: sec.root.evenW((sec.width - 8) / 2); label: "Power Prof."; active: sec.root.modPower; onActivated: sec.root.modPower = !sec.root.modPower }
        ControlTile { root: sec.root; width: sec.root.evenW((sec.width - 8) / 2); label: "Bluetooth"; active: sec.root.modBluetooth; onActivated: sec.root.modBluetooth = !sec.root.modBluetooth }
        ControlTile { root: sec.root; width: sec.root.evenW((sec.width - 8) / 2); label: "Network"; active: sec.root.modNetwork; enabled: sec.root.networkMode !== "wifi"; onActivated: sec.root.modNetwork = !sec.root.modNetwork }
        ControlTile { root: sec.root; width: sec.root.evenW((sec.width - 8) / 2); label: "Quick tools"; active: sec.root.modQuick; onActivated: sec.root.modQuick = !sec.root.modQuick }
        ControlTile { root: sec.root; width: sec.root.evenW((sec.width - 8) / 2); label: "Status"; active: sec.root.modStatus; onActivated: sec.root.modStatus = !sec.root.modStatus }
        ControlTile { root: sec.root; width: sec.root.evenW((sec.width - 8) / 2); label: "CPU"; active: sec.root.modCpu; onActivated: sec.root.modCpu = !sec.root.modCpu }
        ControlTile { root: sec.root; width: sec.root.evenW((sec.width - 8) / 2); label: "Volume"; active: sec.root.modVolume; onActivated: sec.root.modVolume = !sec.root.modVolume }
        ControlTile { root: sec.root; width: sec.root.evenW((sec.width - 8) / 2); label: "Now playing"; active: sec.root.modMpris; onActivated: sec.root.modMpris = !sec.root.modMpris }
        ControlTile { root: sec.root; width: sec.root.evenW((sec.width - 8) / 2); label: "Battery"; visible: sec.root.hasBattery; active: true; enabled: false }
        ControlTile { root: sec.root; width: sec.root.evenW((sec.width - 8) / 2); label: "Storage"; active: sec.root.modStorage; onActivated: sec.root.modStorage = !sec.root.modStorage }
        ControlTile { root: sec.root; width: sec.root.evenW((sec.width - 8) / 2); label: "CPU temp"; active: sec.root.modCpuTemperature; onActivated: sec.root.modCpuTemperature = !sec.root.modCpuTemperature }
        ControlTile { root: sec.root; width: sec.root.evenW((sec.width - 8) / 2); label: "GPU"; active: sec.root.modGpu; onActivated: sec.root.modGpu = !sec.root.modGpu }
        ControlTile { root: sec.root; width: sec.root.evenW((sec.width - 8) / 2); label: "Weather"; active: sec.root.modWeather; onActivated: sec.root.modWeather = !sec.root.modWeather }
    }

    Rectangle { width: parent.width; height: 1; color: sec.root.sep }

    UiText {
        text: "WIDGET COLOR"
        color: sec.root.sumiHi
        font.family: sec.root.mono
        font.pixelSize: 10
        font.letterSpacing: 1
    }

    Grid {
        width: parent.width
        columns: 3
        columnSpacing: 6
        rowSpacing: 6

        Repeater {
            model: widgetGidModel
            delegate: ControlTile {
                id: gidTile
                required property string gid
                required property string name
                root: sec.root
                width: sec.root.evenW((sec.width - 12) / 3)
                label: name
                active: sec.colorGid === gid
                accent: sec.root.widgetHasFill(gid) ? sec.root.widgetAssignedColor(gid) : sec.root.seal
                onActivated: sec.colorGid = (sec.colorGid === gidTile.gid ? "" : gidTile.gid)
            }
        }
    }

    Row {
        width: parent.width
        visible: sec.colorGid !== ""
        spacing: 6

        Repeater {
            model: sec.swatchOrder
            delegate: Rectangle {
                id: sw
                required property string modelData
                width: sec.root.evenW((sec.width - 42) / 8)
                height: 22
                radius: sec.root.tileRadius
                color: modelData === "inherit" ? sec.root.fillIdle : sec.root.paletteColor(modelData)
                border.width: 1
                border.color: sec.root.widgetPaletteId(sec.colorGid) === modelData ? sec.root.ink : sec.root.sep

                UiText {
                    anchors.centerIn: parent
                    visible: sw.modelData === "inherit"
                    text: "\u2013"
                    color: sec.root.sumi
                    font.family: sec.root.mono
                    font.pixelSize: 11
                }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: sec.root.setWidgetPaletteColor(sec.colorGid, sw.modelData)
                }
            }
        }
    }

    Row {
        width: parent.width
        visible: sec.colorGid !== ""
        spacing: 8

        ControlTile {
            root: sec.root
            width: sec.root.evenW((sec.width - 8) / 2)
            label: "Border"
            active: sec.root.widgetHasBorder(sec.colorGid)
            onActivated: sec.root.setWidgetBorderEnabled(sec.colorGid, !sec.root.widgetHasBorder(sec.colorGid))
        }

        ControlTile {
            root: sec.root
            width: sec.root.evenW((sec.width - 8) / 2)
            label: "Text: " + sec.root.widgetTone(sec.colorGid)
            active: sec.root.widgetTone(sec.colorGid) !== "auto"
            enabled: sec.root.widgetHasFill(sec.colorGid)
            onActivated: sec.cycleTone()
        }
    }

    ControlTile {
        root: sec.root
        width: parent.width
        visible: sec.colorGid !== ""
        label: "Reset this widget"
        onActivated: sec.root.resetWidgetColor(sec.colorGid)
    }

    Rectangle { width: parent.width; height: 1; color: sec.root.sep }

    ControlTile {
        root: sec.root
        width: parent.width
        label: sec.compactOpen ? "Compact Display  ▾" : "Compact Display  ▸"
        active: sec.compactOpen
        onActivated: sec.compactOpen = !sec.compactOpen
    }

    Grid {
        visible: sec.compactOpen
        width: parent.width
        columns: 2
        columnSpacing: 8
        rowSpacing: 6

        ControlCompactToggle { root: sec.root; width: sec.root.evenW((sec.width - 8) / 2); label: "Network"; active: sec.root.compactNetwork; onToggled: sec.root.compactNetwork = !sec.root.compactNetwork }
        ControlCompactToggle { root: sec.root; width: sec.root.evenW((sec.width - 8) / 2); label: "Battery"; visible: sec.root.hasBattery; active: sec.root.compactBattery; onToggled: sec.root.compactBattery = !sec.root.compactBattery }
        ControlCompactToggle { root: sec.root; width: sec.root.evenW((sec.width - 8) / 2); label: "Brightness"; visible: sec.root.hasBacklight; active: sec.root.compactBrightness; onToggled: sec.root.compactBrightness = !sec.root.compactBrightness }
        ControlCompactToggle { root: sec.root; width: sec.root.evenW((sec.width - 8) / 2); label: "Bluetooth"; active: sec.root.compactBluetooth; onToggled: sec.root.compactBluetooth = !sec.root.compactBluetooth }
        ControlCompactToggle { root: sec.root; width: sec.root.evenW((sec.width - 8) / 2); label: "Power"; active: sec.root.compactPower; onToggled: sec.root.compactPower = !sec.root.compactPower }
        ControlCompactToggle { root: sec.root; width: sec.root.evenW((sec.width - 8) / 2); label: "CPU"; active: sec.root.compactCpu; onToggled: sec.root.compactCpu = !sec.root.compactCpu }
        ControlCompactToggle { root: sec.root; width: sec.root.evenW((sec.width - 8) / 2); label: "Memory"; active: sec.root.compactMemory; onToggled: sec.root.compactMemory = !sec.root.compactMemory }
        ControlCompactToggle { root: sec.root; width: sec.root.evenW((sec.width - 8) / 2); label: "Volume"; active: sec.root.compactVolume; onToggled: sec.root.compactVolume = !sec.root.compactVolume }
        ControlCompactToggle { root: sec.root; width: sec.root.evenW((sec.width - 8) / 2); label: "Now playing"; active: sec.root.compactMpris; onToggled: sec.root.compactMpris = !sec.root.compactMpris }
    }
}
