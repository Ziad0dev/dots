pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Io
import "../../modules"

// Contribution heatmap (after dhrruvsharma/shell's GhCalendar).
// From gh's GraphQL API, fetched when the popout opens, at most every half hour.
Item {
    id: heat
    required property QtObject root

    property int ghYearTotal: 0
    property int ghStreak: 0
    property int ghMax: 0
    property double ghCalAt: 0
    property bool hasData: false

    readonly property int gapPx: 2
    readonly property int cols: 28
    readonly property real cell: Math.floor((width + gapPx) / cols) - gapPx

    visible: hasData
    height: visible ? 7 * (cell + gapPx) + 18 : 0

    ListModel { id: daysModel }

    function refreshIfStale(): void {
        if (Date.now() - ghCalAt > 30 * 60 * 1000) ghCalProc.running = true
    }

    function computeStreak(weeks): int {
        const days = [].concat.apply([], weeks)
        let n = 0
        let i = days.length - 1
        if (i >= 0 && days[i] === 0) i--
        for (; i >= 0 && days[i] > 0; i--) n++
        return n
    }

    function computeMax(weeks): int {
        let m = 0
        for (let w = 0; w < weeks.length; w++)
            for (let d = 0; d < weeks[w].length; d++) m = Math.max(m, weeks[w][d])
        return m
    }

    function levelFor(count: int, maxVal: int): int {
        if (count <= 0 || maxVal <= 0) return 0
        return Math.min(4, 1 + Math.floor(3.999 * count / maxVal))
    }

    function loadCalendar(raw: string): void {
        try {
            const r = JSON.parse(raw)
            const weeks = Array.isArray(r[1]) ? r[1] : []
            ghYearTotal = Number(r[0]) || 0
            ghStreak = computeStreak(weeks)
            ghMax = computeMax(weeks)
            ghCalAt = Date.now()
            rebuildCells(weeks)
        } catch (e) {}
    }

    function rebuildCells(weeks): void {
        daysModel.clear()
        const shown = weeks.slice(-cols)
        for (let w = 0; w < shown.length; w++) {
            const days = shown[w]
            const pad = w === 0 ? Math.max(0, 7 - days.length) : 0
            for (let p = 0; p < pad; p++) daysModel.append({ level: -1 })
            for (let d = 0; d < days.length; d++) daysModel.append({ level: levelFor(days[d], ghMax) })
        }
        hasData = shown.length > 0
    }

    Process {
        id: ghCalProc
        command: ["gh", "api", "graphql",
            "-f", "query={viewer{contributionsCollection{contributionCalendar{totalContributions weeks{contributionDays{contributionCount}}}}}}",
            "--jq", ".data.viewer.contributionsCollection.contributionCalendar | [.totalContributions, [.weeks[] | [.contributionDays[].contributionCount]]] | @json"]
        stdout: StdioCollector {
            onStreamFinished: heat.loadCalendar(this.text)
        }
    }

    Grid {
        rows: 7
        flow: Grid.TopToBottom
        rowSpacing: heat.gapPx
        columnSpacing: heat.gapPx

        Repeater {
            model: daysModel
            delegate: Rectangle {
                required property int level
                width: heat.cell
                height: heat.cell
                radius: 1
                color: level < 0 ? "transparent"
                    : level === 0
                        ? Qt.rgba(heat.root.ink.r, heat.root.ink.g, heat.root.ink.b, 0.07)
                        : Qt.rgba(heat.root.seal.r, heat.root.seal.g, heat.root.seal.b, [0, 0.3, 0.5, 0.75, 1][level])
            }
        }
    }

    UiText {
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        text: heat.ghYearTotal + " contributions this year"
        color: heat.root.sumi
        font.family: heat.root.mono
        font.pixelSize: 10
    }

    UiText {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        text: heat.ghStreak > 0 ? heat.ghStreak + "-day streak" : "no streak"
        color: heat.ghStreak > 0 ? heat.root.seal : heat.root.sumi
        font.family: heat.root.mono
        font.pixelSize: 10
    }
}
