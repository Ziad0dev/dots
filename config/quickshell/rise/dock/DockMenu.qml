pragma ComponentBehavior: Bound

import QtQuick
import "../modules"

// Right-click context menu beside a dock icon.
Rectangle {
    id: menu
    required property QtObject dock
    required property QtObject ctrl
    required property Item shelf
    required property bool shelfHovered

    signal closed()

    property variant app: null
    property real anchorY: 0

    visible: dock.menuOpen && app !== null && dock.shown
    x: shelf.x + shelf.width + 10
    y: Math.max(8, Math.min(dock.height - height - 8, anchorY - height / 2))
    width: 190
    height: menuCol.implicitHeight + 12
    radius: 12
    color: Qt.rgba(dock.root.paper.r, dock.root.paper.g, dock.root.paper.b, 0.95)
    border.width: 1
    border.color: Qt.rgba(dock.root.ink.r, dock.root.ink.g, dock.root.ink.b, 0.12)

    function openFor(targetApp, item) {
        menu.app = targetApp
        menu.anchorY = item.mapToItem(null, 0, item.height / 2).y
        dock.menuOpen = true
    }
    function close() {
        dock.menuOpen = false
        menu.closed()
    }

    readonly property variant actions: !app ? [] : [
        {
            label: app.pinned ? "Remove from dock" : "Keep in dock",
            run: function () { app.pinned ? ctrl.unpin(app.id) : ctrl.pin(app.id) }
        },
        {
            label: "New window",
            run: function () { ctrl.launch(app) },
            show: !!app.entry
        },
        {
            label: ctrl.hasMinimized(app) ? "Restore" : "Minimize",
            run: function () { ctrl.hasMinimized(app) ? ctrl.restoreApp(app) : ctrl.minimizeApp(app) },
            show: ctrl.windowsOf(app).length > 0
        },
        {
            label: "Quit",
            run: function () { ctrl.quit(app) },
            show: ctrl.windowsOf(app).length > 0
        }
    ].filter(function (a) { return a.show !== false })

    Column {
        id: menuCol
        x: 6; y: 6
        width: parent.width - 12
        Repeater {
            model: menu.actions
            delegate: Rectangle {
                id: actRow
                required property variant modelData
                width: menuCol.width; height: 30; radius: 8
                color: actMa.containsMouse ? menu.dock.root.fillHover : "transparent"
                UiText {
                    x: 10; anchors.verticalCenter: parent.verticalCenter
                    text: actRow.modelData.label
                    color: actRow.modelData.label === "Quit" ? menu.dock.root.barAlert : menu.dock.root.ink
                    font.family: menu.dock.root.mono; font.pixelSize: 12
                }
                MouseArea {
                    id: actMa
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: { actRow.modelData.run(); menu.close() }
                }
            }
        }
    }

    HoverHandler {
        id: menuHover
        onHoveredChanged: {
            if (hovered) menuCloser.stop()
            else if (!menu.shelfHovered) menuCloser.restart()
        }
    }
    Timer { id: menuCloser; interval: 900; onTriggered: if (!menuHover.hovered && !menu.shelfHovered) menu.close() }
}
