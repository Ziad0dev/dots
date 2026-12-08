pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

// Claude Code usage pill: the Claude glyph with a bottom-up 5h usage fill;
// clicking opens the AiUsagePanel. root.modAi is the on/off toggle for the pill.
Item {
    id: rootMod
    // folded readings show while true (the bar sets it from hover)
    property bool detail: true
    required property QtObject root
    property string gid: "G7"

    // ── process detection is local (drives the pill's visibility); usage data is
    //    read straight from root.aiCl* — the one parse in ThemeAiUsage.qml that
    //    AiUsagePanel renders from too ──
    property bool clActive: false
    property bool agyActive: false

    // ── signal: running OR fresh non-zero usage ──
    readonly property bool clSignal: clActive || (root.aiClPct5h > 0 && root.aiClFresh)
    readonly property bool agySignal: agyActive || (root.aiAgyTokens5h > 0 && root.aiAgyFresh)

    readonly property int  pct5hStep: Math.round(root.aiClPct5h / 5) * 5

    // show whenever the gate is on AND Claude or Antigravity is running or has fresh usage
    readonly property bool shown: (clSignal || agySignal) && root.modAi

    readonly property string tooltipText: {
        var lines = []
        if (root.aiClHas || clActive) {
            lines.push("Claude Code")
            var cr = root.aiFmtReset(root.aiClReset5hTs)
            lines.push("5h: " + root.aiClPct5h + "%" + (cr ? "  (reset in " + cr + ")" : ""))
            var c7 = root.aiFmtReset(root.aiClReset7dTs)
            if (root.aiClPct7d > 0) lines.push("7d: " + root.aiClPct7d + "%" + (c7 ? "  (reset in " + c7 + ")" : ""))
            if (root.aiClTokens)    lines.push(root.aiClTokens + " tokens" + (root.aiClRate ? "  · " + root.aiClRate : ""))
            if (root.aiClToday > 0) lines.push("today: " + (root.aiClToday / 1e6).toFixed(2) + "M tok")
        }
        if (root.aiAgyHas || agyActive) {
            if (lines.length) lines.push("")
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
        id: detectClaude
        // Nix wraps the binary, so the process is ".claude-wrapped"; the Chrome
        // native host runs the same binary and is skipped. pgrep alone, no shell.
        stdinEnabled: false
        command: ["pgrep", "-ax", "\\.?claude(-wrapped)?"]
        stdout: StdioCollector {
            onStreamFinished: rootMod.clActive = String(this.text || "").split("\n")
                .some(l => l.trim() !== "" && l.indexOf("--chrome-native-host") < 0)
        }
    }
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
            detectClaude.running = false; detectClaude.running = true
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

        // Claude nerd-font glyph with bottom-to-top usage fill
        Item {
            id: iconItem
            visible: rootMod.clSignal
            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: 15
            implicitHeight: 15
            width: implicitWidth
            height: implicitHeight

            Item {
                anchors.centerIn: parent
                implicitWidth: glyphBase.implicitWidth
                implicitHeight: glyphBase.implicitHeight

                UiText {
                    id: glyphBase
                    text: String.fromCodePoint(0xF167A)
                    renderType: Text.QtRendering
                    color: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.25)
                    font.family: root.mono
                    font.pixelSize: 14
                }
                Item {
                    clip: true
                    width: parent.width
                    anchors.bottom: parent.bottom
                    height: rootMod.pct5hStep > 0
                        ? Math.min(parent.height, Math.max(parent.height * rootMod.pct5hStep / 100, parent.height * 0.25))
                        : 0
                    Behavior on height { Anim { kind: "size"; ms: 600 } }
                    UiText {
                        anchors.bottom: parent.bottom
                        text: String.fromCodePoint(0xF167A)
                        renderType: Text.QtRendering
                        color: root.seal
                        font.family: root.mono
                        font.pixelSize: 14
                        Behavior on color { CAnim { ms: 200 } }
                    }
                }
            }
        }

        DetailFold {
            visible: rootMod.clSignal
            anchors.verticalCenter: parent.verticalCenter
            shown: rootMod.detail || root.aiClBlocked
            contentWidth: foldValue3.implicitWidth
            contentHeight: foldValue3.implicitHeight
            UiText {
                id: foldValue3
                anchors.verticalCenter: parent.verticalCenter
                text: root.aiClBlocked
                    ? "BLK"
                    : (rootMod.clSignal ? String(root.aiClPct5h).padStart(2, "0") + "%" : "··")
                color: root.aiClBlocked ? root.barAlert : root.barValue
                font.family: root.mono
                font.pixelSize: 12
                Behavior on color { CAnim { ms: 200 } }
            }
        }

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
