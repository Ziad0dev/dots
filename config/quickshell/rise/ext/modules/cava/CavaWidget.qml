pragma ComponentBehavior: Bound
// Ported from dhrruvsharma/shell (quickshell/modules/cava/CavaWidget.qml), GPL-3.0-or-later.
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.ext.services as Services
import qs.ext.components
import qs.ext.Core
import qs.ext.colors

// Draggable desktop cava visualizer.
//
// Two windows share the persisted geometry in Services.CavaWidget:
//  - display: WlrLayer.Bottom, fully click-through, shown while enabled.
//  - edit:    WlrLayer.Top, focusable, shown while editMode; a drag frame with
//             move/resize/skew handles and a small toolbar. Exiting persists.
//
// Toggled/edited via IPC (see shell.qml): cavaWidget.toggle / .edit / .reset,
// and from the Themes panel's Widgets tab. Drag the widget itself to move it:
// while held, the display surface grows to the whole screen so the box moves
// with plain Qt dragging, then shrinks back around it.
Scope {
    id: root

    property bool editMode: false

    // accentColor holds one of:
    //   ""            -> Auto: follow the wallpaper (theme primary), live.
    //   "@<role>"     -> follow that theme role live (re-reads matugen output).
    //   "#rrggbb"     -> a fixed literal colour.
    // Resolving through a function keeps the binding reactive: whichever
    // Colors.<role> it reads becomes a dependency, so a matugen rewrite of
    // Colors.json repaints the widget automatically.
    readonly property color resolvedAccent: root.resolveAccent(Services.CavaWidget.accentColor)

    function resolveAccent(a) {
        if (!a || a.length === 0)
            return Colors.primary;
        if (a.charAt(0) === "@")
            return root.roleColor(a.substring(1));
        return a;
    }
    function roleColor(name) {
        switch (name) {
        case "secondary":
            return Colors.secondary;
        case "tertiary":
            return Colors.tertiary;
        case "error":
            return Colors.error;
        case "on_surface":
            return Colors.on_surface;
        default:
            return Colors.primary;
        }
    }

    function toggle() {
        Services.CavaWidget.enabled = !Services.CavaWidget.enabled;
        Services.CavaWidget.save();
    }
    function enterEdit() {
        Services.CavaWidget.enabled = true;
        root.editMode = true;
    }
    function exitEdit() {
        root.editMode = false;
        Services.CavaWidget.save();
    }
    function edit() {
        if (root.editMode)
            root.exitEdit();
        else
            root.enterEdit();
    }

    // Run cava only while the widget wants it; `when` avoids fighting other
    // consumers of the shared Cava.running flag (it only ever forces true).
    Binding {
        target: Services.Cava
        property: "running"
        value: true
        // rise: not while windows cover the widget (cava and the shader ran
        // at full rate for nobody: ~15% GPU)
        when: (Services.CavaWidget.enabled && !Services.Hyprland.covered(root.widgetScreen)) || root.editMode
    }

    // ---- display (desktop, click-through) --------------------------------
    // rise: on the desktop widgets' screen (unset, the compositor picked one)
    readonly property ShellScreen widgetScreen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null

    PanelWindow {
        id: displayWin
        screen: root.widgetScreen
        visible: Services.CavaWidget.enabled && !root.editMode && !Services.Hyprland.covered(root.widgetScreen)
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Bottom
        WlrLayershell.namespace: "quickshell-deskcava"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore

        // The surface only covers the widget, not the whole screen. Every
        // repaint of a Bottom-layer surface makes Hyprland recomposite what is
        // above it, so a fullscreen surface redrawing at cava's framerate made
        // the whole desktop expensive. The square is centred on the box and
        // wide enough for any rotation and for the skew (which shears about
        // the box's top-left, pushing one corner further out), with slack for
        // the 3D tilt's perspective and the hover margin + gear.
        readonly property real boxCX: Services.CavaWidget.posX + Services.CavaWidget.boxWidth / 2
        readonly property real boxCY: Services.CavaWidget.posY + Services.CavaWidget.boxHeight / 2
        readonly property real extent: Math.ceil(Math.hypot(
            Services.CavaWidget.boxWidth + 2 * Math.abs(Services.CavaWidget.skew) * Services.CavaWidget.boxHeight,
            Services.CavaWidget.boxHeight) / 2 * 1.2) + 32
        readonly property real screenW: displayWin.screen ? displayWin.screen.width : 100000
        readonly property real screenH: displayWin.screen ? displayWin.screen.height : 100000
        readonly property int restX: Math.max(0, Math.floor(displayWin.boxCX - displayWin.extent))
        readonly property int restY: Math.max(0, Math.floor(displayWin.boxCY - displayWin.extent))
        // Held for a drag: the surface covers the screen (see the header).
        property bool held: false
        readonly property bool full: displayWin.width >= displayWin.screenW - 1 && displayWin.height >= displayWin.screenH - 1
        readonly property int winX: displayWin.held ? 0 : displayWin.restX
        readonly property int winY: displayWin.held ? 0 : displayWin.restY

        anchors {
            left: true
            top: true
        }
        margins.left: displayWin.winX
        margins.top: displayWin.winY
        implicitWidth: displayWin.held ? displayWin.screenW : Math.max(1, Math.min(displayWin.screenW, Math.ceil(displayWin.boxCX + displayWin.extent)) - displayWin.restX)
        implicitHeight: displayWin.held ? displayWin.screenH : Math.max(1, Math.min(displayWin.screenH, Math.ceil(displayWin.boxCY + displayWin.extent)) - displayWin.restY)

        // Input region = the box plus a small margin (so the gear at the
        // corner is included). Only this area catches the mouse; the rest of
        // the desktop stays click-through. Being in the mask is also what lets
        // us detect hover at all — regions outside it never see the pointer.
        mask: Region { item: hoverZone }

        // Children keep using screen coordinates (posX/posY); this shifts them
        // into the smaller surface.
        Item {
            x: displayWin.full ? 0 : -displayWin.restX
            y: displayWin.full ? 0 : -displayWin.restY

            Item {
                id: hoverZone
                x: Services.CavaWidget.posX - 16
                y: Services.CavaWidget.posY - 16
                width: Services.CavaWidget.boxWidth + 32
                height: Services.CavaWidget.boxHeight + 32

                // Hover (for the gear) and dragging the widget around.
                MouseArea {
                    id: hoverArea

                    property real pressX: 0
                    property real pressY: 0

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    onPressed: mouse => {
                        pressX = mouse.x;
                        pressY = mouse.y;
                        displayWin.held = true;
                    }
                    onPositionChanged: mouse => {
                        if (!pressed || !displayWin.full)
                            return;
                        Services.CavaWidget.posX = Math.round(Math.max(0, Math.min(displayWin.screenW - Services.CavaWidget.boxWidth, Services.CavaWidget.posX + mouse.x - pressX)));
                        Services.CavaWidget.posY = Math.round(Math.max(0, Math.min(displayWin.screenH - Services.CavaWidget.boxHeight, Services.CavaWidget.posY + mouse.y - pressY)));
                    }
                    onReleased: {
                        displayWin.held = false;
                        Services.CavaWidget.save();
                    }
                    onCanceled: displayWin.held = false
                }
            }

            CavaVisual {
                accentColor: root.resolvedAccent
                x: Services.CavaWidget.posX
                y: Services.CavaWidget.posY
                width: Services.CavaWidget.boxWidth
                height: Services.CavaWidget.boxHeight
                rotation: Services.CavaWidget.rotation
                // 3D perspective tilt (out-of-plane). Turning about the vertical
                // axis foreshortens the far side; near 90° the bars stack up.
                // NOTE: origin must be a resolvable reference — a bare `width` here
                // resolves to the file root (NaN), which poisons the matrix once the
                // angle is non-zero and flings the widget away. Use the box size.
                transform: [
                    Rotation {
                        origin.x: Services.CavaWidget.boxWidth / 2
                        origin.y: Services.CavaWidget.boxHeight / 2
                        axis.x: 1; axis.y: 0; axis.z: 0
                        angle: Services.CavaWidget.tiltX
                    },
                    Rotation {
                        origin.x: Services.CavaWidget.boxWidth / 2
                        origin.y: Services.CavaWidget.boxHeight / 2
                        axis.x: 0; axis.y: 1; axis.z: 0
                        angle: Services.CavaWidget.tiltY
                    }
                ]
            }

            // Small gear that enters edit mode. Hidden until the pointer is over
            // the widget, then fades in. Pinned to the box's top-right corner.
            Rectangle {
                id: editBtn
                width: 26
                height: 26
                radius: 13
                x: Services.CavaWidget.posX + Services.CavaWidget.boxWidth - width / 2
                y: Services.CavaWidget.posY - height / 2
                readonly property bool shown: hoverArea.containsMouse || editBtnArea.containsMouse
                color: editBtnArea.containsMouse ? root.resolvedAccent : Colors.surface_container_high
                border.color: root.resolvedAccent
                border.width: 1
                opacity: editBtn.shown ? (editBtnArea.containsMouse ? 1 : 0.85) : 0

                MaterialIcon {
                    anchors.centerIn: parent
                    text: Icons.settings
                    font.pixelSize: 15
                    color: editBtnArea.containsMouse ? Colors.background : root.resolvedAccent
                }

                MouseArea {
                    id: editBtnArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.enterEdit()
                }

                Behavior on opacity {
                    NumberAnimation { duration: 120 }
                }
            }
        }
    }

    // ---- edit (above windows, interactive) -------------------------------
    // Created only while editing: it holds a second live visualizer (and a
    // full-screen surface's worth of items) that would otherwise update
    // with every cava frame while hidden.
    LazyLoader {
        active: root.editMode

        CavaEditWindow {
            screen: root.widgetScreen
            resolvedAccent: root.resolvedAccent
            onExitRequested: root.exitEdit()
        }
    }
}
