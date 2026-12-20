pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

// AI usage pill (Antigravity / Google Neon): glyph + compact token readout;
// clicking opens the AiUsagePanel. root.modAi is the on/off toggle for the pill.
Item {
    id: rootMod
    // folded readings show while true (the bar sets it from hover)
    property bool detail: true
    required property QtObject root
    property string gid: "G7"

    // ── process detection is local (drives the pill's visibility); usage data is
    //    read straight from root.aiAgy* — the one parse in ThemeAiUsage.qml that
    //    AiUsagePanel renders from too ──
    property bool agyActive: false

    // ── signal: running OR fresh non-zero usage ──
    readonly property bool agySignal: agyActive || (root.aiAgyTokens5h > 0 && root.aiAgyFresh)

    // show whenever the gate is on AND Antigravity is running or has fresh usage
    readonly property bool shown: agySignal && root.modAi

    readonly property string tooltipText: {
        var lines = []
        if (root.aiAgyHas || agyActive) {
            lines.push("Antigravity" + (root.aiAgyModel ? " · " + root.aiAgyModel : ""))
            lines.push("5h: " + root.aiFmtTok(root.aiAgyTokens5h) + "  · today: " + root.aiFmtTok(root.aiAgyTokensToday) + "  · 7d: " + root.aiFmtTok(root.aiAgyTokens7d))
            if (root.aiAgyRate) lines.push("rate: " + root.aiAgyRate)
            if (root.aiNeonHas) {
                lines.push("Google Neon: " + root.aiFmtTok(root.aiNeonTokens5h) + " (5h) · " + root.aiFmtTok(root.aiNeonTokensToday) + " (today) · " + root.aiFmtTok(root.aiNeonTokens7d) + " (7d)")
            }
        }
        return lines.length ? lines.join("\n") : "AI usage"
    }

    // keep rendered until the collapse animation finishes
    visible: implicitWidth > 0.5
    implicitWidth: shown ? row.implicitWidth + 18 : 0
    implicitHeight: 28
    opacity: shown ? 1 : 0

    Behavior on opacity { Anim { kind: "effects"; ms: 140 } }

    // ── process detection ──
    Process {
        id: detectAgy
        stdinEnabled: false
        command: ["pgrep", "-ax", "\\.?agy(-wrapped)?|antigravity"]
        stdout: StdioCollector {
            onStreamFinished: rootMod.agyActive = String(this.text || "").split("\n")
                .some(l => l.trim() !== "")
        }
    }
    Timer {
        // each check scans /proc (~25 ms of CPU); a usage pill needn't know
        // within 5 s, and its numbers only refresh every 10 min anyway
        interval: 15000; running: root.modAi || root.isPanelOpen("aiUsage"); repeat: true; triggeredOnStart: true
        onTriggered: {
            detectAgy.running = false; detectAgy.running = true
        }
    }

    // ── background pill ──
    Rectangle {
        x: 0; anchors.verticalCenter: parent.verticalCenter
        width: Math.round(row.width) + 18
        height: root.pillH; radius: root.pillRadius
        color: root.widgetFillColor(rootMod.gid)
        border.color: root.widgetBorderColor(rootMod.gid)
        border.width: root.widgetBorderWidth(rootMod.gid)
        PillShadow { theme: root }
    }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 5

        // Antigravity / Google Neon glyph + compact token readout
        UiText {
            visible: rootMod.agySignal
            anchors.verticalCenter: parent.verticalCenter
            text: "✦"
            color: root.aiNeonHas ? root.seal : root.barValue
            font.family: root.mono
            font.pixelSize: 13
            Behavior on color { CAnim { ms: 200 } }
        }

        DetailFold {
            visible: rootMod.agySignal
            anchors.verticalCenter: parent.verticalCenter
            shown: rootMod.detail
            contentWidth: foldAgyVal.implicitWidth
            contentHeight: foldAgyVal.implicitHeight
            UiText {
                id: foldAgyVal
                anchors.verticalCenter: parent.verticalCenter
                text: root.aiAgyHas
                    ? root.aiFmtTok(root.aiAgyTokens5h > 0 ? root.aiAgyTokens5h : root.aiAgyTokensToday)
                    : "··"
                color: root.barValue
                font.family: root.mono
                font.pixelSize: 12
                Behavior on color { CAnim { ms: 200 } }
            }
        }
    }

    TooltipMixin { id: tip; root: rootMod.root; owner: rootMod; text: rootMod.tooltipText; popout: "aiUsage" }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true; cursorShape: Qt.PointingHandCursor
        onEntered: if (shown) { root.refreshAiUsage(); tip.show() }
        onExited: { tip.hide() }
        onClicked: { tip.hide(); root.popout.click("aiUsage") }
    }
}
