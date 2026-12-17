pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import "../modules"

// G10: Omarchy 4.5-style quick tools — active tools stay visible, the rest fold
// away until hovered or a popout is open.
Item {
    id: qcGroup
    required property QtObject root
    required property ShellScreen screen

    readonly property QtObject r: root
    property bool hovered: false
    readonly property bool revealed: hovered || qcHide.running
        || r.isPanelOpen("tailscale") || r.isPanelOpen("worldClock")
        || r.isPanelOpen("reminder") || r.isPanelOpen("layout")
        || r.isPanelOpen("keybinds") || r.isPanelOpen("wallpaperPicker")

    Timer { id: qcHide; interval: 350 }
    HoverHandler {
        onHoveredChanged: {
            qcGroup.hovered = hovered
            if (!hovered) qcHide.restart()
        }
    }

    visible: implicitWidth > 0.5
    implicitWidth: r.modQuick ? Math.round(qcRow.implicitWidth) + 16 : 0
    implicitHeight: 28
    opacity: r.modQuick ? 1 : 0
    Behavior on implicitWidth { Anim { kind: "size"; ms: 250 } }
    Behavior on opacity { Anim { kind: "effects"; ms: 140 } }

    Rectangle {
        anchors.centerIn: parent
        width: parent.implicitWidth; height: qcGroup.r.pillH; radius: qcGroup.r.pillRadius
        color: qcGroup.r.widgetFillColor("G10")
        border.color: qcGroup.r.widgetBorderColor("G10")
        border.width: qcGroup.r.widgetBorderWidth("G10")
        PillShadow { theme: qcGroup.r }
    }

    Row {
        id: qcRow
        anchors.verticalCenter: parent.verticalCenter
        x: Math.round((parent.width - width) / 2)
        spacing: 4

        // shown when everything is folded, so there's something to hover
        IconText {
            anchors.verticalCenter: parent.verticalCenter
            visible: !qcGroup.revealed && !qcIdle.shown && !qcNight.shown && !qcHdr.shown && !qcVpn.shown
                && !qcTs.shown && !qcRem.shown && !qcLlm.shown && !qcQbt.shown && !qcLayout.shown
            text: "more_horiz"
            font.pixelSize: 16
            color: Qt.rgba(qcGroup.r.ink.r, qcGroup.r.ink.g, qcGroup.r.ink.b, 0.55)
        }

        QuickReveal {
            id: qcIdle; revealed: qcGroup.revealed; active: idleW.on; contentWidth: idleW.implicitWidth
            IdleInhibitorWidget { id: idleW; root: qcGroup.root; anchors.verticalCenter: parent.verticalCenter }
        }
        QuickReveal {
            id: qcNight; revealed: qcGroup.revealed; active: nightW.on; contentWidth: nightW.implicitWidth
            NightLightWidget { id: nightW; root: qcGroup.root; anchors.verticalCenter: parent.verticalCenter }
        }
        QuickReveal {
            id: qcHdr; revealed: qcGroup.revealed; active: hdrW.on
            available: hdrW.available; contentWidth: hdrW.implicitWidth
            HdrWidget { id: hdrW; root: qcGroup.root; anchors.verticalCenter: parent.verticalCenter }
        }
        QuickReveal {
            id: qcVpn; revealed: qcGroup.revealed; active: vpnW.on || vpnW.busy; contentWidth: vpnW.implicitWidth
            VpnWidget { id: vpnW; root: qcGroup.root; anchors.verticalCenter: parent.verticalCenter }
        }
        QuickReveal {
            id: qcTs; revealed: qcGroup.revealed; active: qcGroup.r.tsUp
            available: qcGroup.r.tsAvailable; contentWidth: tsW.implicitWidth
            BarToolButton {
                id: tsW
                root: qcGroup.root; anchors.verticalCenter: parent.verticalCenter
                flag: "tailscale"; icon: "hub"; lit: qcGroup.root.tsUp
                tooltipText: qcGroup.root.tsUp ? "Tailscale: connected" : "Tailscale: " + qcGroup.root.tsState
            }
        }
        QuickReveal {
            id: qcLayout; revealed: qcGroup.revealed; active: qcGroup.root.wsLayoutCurrent !== "dwindle"
            contentWidth: layW.implicitWidth
            BarToolButton {
                id: layW
                root: qcGroup.root; anchors.verticalCenter: parent.verticalCenter
                flag: "layout"; icon: qcGroup.root.wsLayoutIcon(qcGroup.root.wsLayoutCurrent)
                lit: qcGroup.root.wsLayoutCurrent !== "dwindle"
                tooltipText: "Layout: " + qcGroup.root.wsLayoutLabel(qcGroup.root.wsLayoutCurrent) + " (Super + T)"
            }
        }
        QuickReveal {
            revealed: qcGroup.revealed; contentWidth: wcW.implicitWidth
            BarToolButton {
                id: wcW
                root: qcGroup.root; anchors.verticalCenter: parent.verticalCenter
                flag: "worldClock"; icon: "public"
                tooltipText: "World clock"
            }
        }
        QuickReveal {
            id: qcRem; revealed: qcGroup.revealed; active: qcGroup.r.remindersCount > 0
            contentWidth: remW.implicitWidth
            BarToolButton {
                id: remW
                root: qcGroup.root; anchors.verticalCenter: parent.verticalCenter
                flag: "reminder"; icon: "alarm"
                lit: qcGroup.root.remindersCount > 0
                badge: qcGroup.root.remindersCount
                tooltipText: {
                    var list = qcGroup.root.remindersList()
                    return list.length > 0 ? "Next reminder: " + list[0].text : "Reminders"
                }
            }
        }
        QuickReveal {
            revealed: qcGroup.revealed; contentWidth: mbW.implicitWidth
            MediaBrowserWidget { id: mbW; root: qcGroup.root; screen: qcGroup.screen; anchors.verticalCenter: parent.verticalCenter }
        }
        QuickReveal {
            revealed: qcGroup.revealed; contentWidth: tdW.implicitWidth
            ThemeDisplayWidget { id: tdW; root: qcGroup.root; screen: qcGroup.screen; anchors.verticalCenter: parent.verticalCenter }
        }
        QuickReveal {
            revealed: qcGroup.revealed; contentWidth: kbW.implicitWidth
            KeybindsWidget { id: kbW; root: qcGroup.root; anchors.verticalCenter: parent.verticalCenter }
        }
        QuickReveal {
            id: qcLlm; revealed: qcGroup.revealed; active: !llmW.idle; contentWidth: llmW.implicitWidth
            LlmWidget { id: llmW; root: qcGroup.root; anchors.verticalCenter: parent.verticalCenter }
        }
        QuickReveal {
            id: qcQbt; revealed: qcGroup.revealed; active: qbtW.busy; contentWidth: qbtW.implicitWidth
            QbtWidget { id: qbtW; root: qcGroup.root; anchors.verticalCenter: parent.verticalCenter }
        }
    }
}
