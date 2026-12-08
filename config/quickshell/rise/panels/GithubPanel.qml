pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import "../modules"
import "github"

PanelWindow {
    id: ghPanel
    required property QtObject root

    screen: root.activePopupScreen

    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "dots-github-inbox"

    readonly property int barBottom: 35
    readonly property int gap: 8

    property string filterText: ""
    property string selectedOrg: ""
    property list<string> orgs: []
    property int totalShown: 0

    property real reveal: root.isPanelOpen("github") ? 1 : 0
    Behavior on reveal {
        Anim { kind: "effects" }
    }
    visible: reveal > 0.001
        || (root.popout.last === "github" && root.popout.shown)
    WlrLayershell.keyboardFocus: root.isPanelOpen("github") && !root.popout.hoverMode
        ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    mask: Region {
        readonly property bool hover: ghPanel.root.popout.hoverMode
        readonly property int gap: ghPanel.root.popout.gap
        x: hover ? popClip.x : 0
        y: hover ? popClip.y - (ghPanel.root.popout.barOnTop ? gap : 0) : 0
        width: hover ? popClip.width : ghPanel.width
        height: hover ? popClip.height + gap : ghPanel.height
    }

    onVisibleChanged: {
        if (!visible) {
            filterText = ""
            selectedOrg = ""
        } else {
            rebuildLists()
            heatmap.refreshIfStale()
        }
    }
    onFilterTextChanged: rebuildLists()
    onSelectedOrgChanged: rebuildLists()
    Component.onCompleted: rebuildLists()

    Connections {
        target: ghPanel.root
        function onGhFeedJsonChanged(): void { ghPanel.rebuildLists() }
        function onGhSeenJsonChanged(): void { ghPanel.rebuildLists() }
    }

    function matches(item): bool {
        if (selectedOrg && String(item.org || "") !== selectedOrg) return false
        if (!filterText) return true
        const q = filterText.toLowerCase()
        return String(item.title || "").toLowerCase().indexOf(q) >= 0
            || String(item.repo || "").toLowerCase().indexOf(q) >= 0
    }

    function filtered(list): var {
        const out = []
        for (let i = 0; i < list.length; i++) if (matches(list[i])) out.push(list[i])
        return out
    }

    function collectOrgs(all): list<string> {
        const seen = {}
        for (let i = 0; i < all.length; i++) {
            const o = String(all[i].org || "")
            if (o) seen[o] = true
        }
        return Object.keys(seen).sort()
    }

    function rebuildLists(): void {
        const prs = root.ghPrsList()
        const reviews = root.ghReviewsList()
        const issues = root.ghIssuesList()
        const mentions = root.ghMentionsList()
        const notifs = root.ghNotificationsList()
        const closed = root.ghClosedList()
        orgs = collectOrgs(prs.concat(reviews, issues, mentions, notifs))
        secPrs.setItems(filtered(prs))
        secReviews.setItems(filtered(reviews))
        secIssues.setItems(filtered(issues))
        secMentions.setItems(filtered(mentions))
        secNotifs.setItems(filtered(notifs))
        secClosed.setItems(filtered(closed))
        totalShown = secPrs.count + secReviews.count + secIssues.count
            + secMentions.count + secNotifs.count + secClosed.count
    }

    MouseArea {
        anchors.fill: parent
        onClicked: ghPanel.root.closePanel("github")
    }

    PopoutClip {
        id: popClip
        root: ghPanel.root
        flag: "github"
        card: card
        Rectangle {
            id: card
            width: 420
            height: Math.min(col.implicitHeight + 24, ghPanel.height - 2 * (ghPanel.barBottom + ghPanel.gap))
            radius: ghPanel.reveal > 0.001 ? ghPanel.root.pillRadius : 0
            color: "transparent"
            border.color: ghPanel.root.pillBorder
            border.width: 0

            x: popClip.cardX
            y: popClip.cardY
            opacity: ghPanel.reveal
            focus: ghPanel.root.isPanelOpen("github")

            Keys.onPressed: function (event) {
                if (event.key === Qt.Key_Escape) {
                    if (ghPanel.filterText) ghPanel.filterText = ""
                    else ghPanel.root.closePanel("github")
                    event.accepted = true
                } else if (event.key === Qt.Key_Backspace) {
                    ghPanel.filterText = ghPanel.filterText.slice(0, -1)
                    event.accepted = true
                } else if (event.text && event.text.length === 1 && event.text >= " ") {
                    ghPanel.filterText += event.text
                    event.accepted = true
                }
            }

            MouseArea { anchors.fill: parent; onClicked: {} }

            Flickable {
                id: scroller
                anchors.fill: parent
                anchors.margins: 12
                contentWidth: width
                contentHeight: col.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: col
                    width: scroller.width
                    spacing: 6

                    Item {
                        width: parent.width
                        height: 20
                        UiText {
                            id: ghUserLbl
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            text: ghPanel.root.ghUser ? "@" + ghPanel.root.ghUser : "GITHUB"
                            color: ghPanel.root.ink
                            font.family: ghPanel.root.mono
                            font.pixelSize: 12
                            font.weight: Font.Medium
                        }
                        UiText {
                            anchors.left: ghUserLbl.right
                            anchors.leftMargin: 10
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            horizontalAlignment: Text.AlignRight
                            elide: Text.ElideLeft
                            text: ghPanel.filterText ? "/" + ghPanel.filterText : ghPanel.root.ghFetchedAgo()
                            color: ghPanel.filterText ? ghPanel.root.seal : ghPanel.root.sumi
                            font.family: ghPanel.root.mono
                            font.pixelSize: 10
                        }
                    }

                    GithubHeatmap {
                        id: heatmap
                        root: ghPanel.root
                        width: parent.width
                    }

                    UiText {
                        visible: ghPanel.root.ghError !== ""
                        width: parent.width
                        textFormat: Text.PlainText
                        text: ghPanel.root.ghError
                        wrapMode: Text.WordWrap
                        color: ghPanel.root.color01
                        font.family: ghPanel.root.mono
                        font.pixelSize: 10
                    }

                    Flow {
                        width: parent.width
                        spacing: 4
                        visible: ghPanel.orgs.length > 1
                        Repeater {
                            model: ghPanel.orgs
                            delegate: Rectangle {
                                id: orgChip
                                required property string modelData
                                readonly property bool picked: ghPanel.selectedOrg === orgChip.modelData
                                height: 18
                                width: orgLabel.implicitWidth + 14
                                radius: 9
                                color: orgChip.picked
                                    ? Qt.rgba(ghPanel.root.seal.r, ghPanel.root.seal.g, ghPanel.root.seal.b, 0.22)
                                    : "transparent"
                                border.width: 1
                                border.color: ghPanel.root.pillBorder
                                UiText {
                                    id: orgLabel
                                    anchors.centerIn: parent
                                    textFormat: Text.PlainText
                                    text: orgChip.modelData
                                    color: orgChip.picked ? ghPanel.root.ink : ghPanel.root.sumi
                                    font.family: ghPanel.root.mono
                                    font.pixelSize: 9
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: ghPanel.selectedOrg = orgChip.picked ? "" : orgChip.modelData
                                }
                            }
                        }
                    }

                    GithubSection { id: secPrs; root: ghPanel.root; label: "PULL REQUESTS"; mode: "open" }
                    GithubSection { id: secReviews; root: ghPanel.root; label: "REVIEW REQUESTS"; mode: "open" }
                    GithubSection { id: secIssues; root: ghPanel.root; label: "ISSUES"; mode: "open" }
                    GithubSection { id: secMentions; root: ghPanel.root; label: "MENTIONS"; mode: "mention" }
                    GithubSection { id: secNotifs; root: ghPanel.root; label: "NOTIFICATIONS"; mode: "notification" }
                    GithubSection { id: secClosed; root: ghPanel.root; label: "RECENTLY CLOSED"; mode: "closed" }

                    UiText {
                        visible: ghPanel.totalShown === 0 && ghPanel.root.ghError === ""
                        width: parent.width
                        text: ghPanel.filterText || ghPanel.selectedOrg ? "nothing matches" : "inbox clear"
                        horizontalAlignment: Text.AlignHCenter
                        color: ghPanel.root.sumi
                        font.family: ghPanel.root.mono
                        font.pixelSize: 11
                    }
                }
            }
        }
    }
}
