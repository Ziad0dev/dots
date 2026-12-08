pragma ComponentBehavior: Bound

import QtQuick
import "../modules"

// Reusable region row of bar widget slots (hover glide, detail fold, drag-drop, split markers).
Row {
    id: slotRow
    required property QtObject barSlot
    required property QtObject island
    required property QtObject reg
    required property ListModel rmodel
    property variant splitsArr: null          // per-gap split flags (split AFTER slot i)
    property variant toggleGap: null          // function(i): toggle the split after slot i
    property alias rep: repeater

    spacing: 6
    height: 32

    // Quiet bar: readings fold away until this side of the bar is hovered
    property bool rowHovered: false
    readonly property bool details: !barSlot.root.barFoldDetails || rowHovered || rowFold.running
        || barSlot.root.anyPopupVisible || barSlot.root.barUnlocked
    HoverHandler {
        onHoveredChanged: {
            slotRow.rowHovered = hovered
            if (!hovered) rowFold.restart()
        }
    }
    Timer { id: rowFold; interval: 600 }

    readonly property int lastVisibleIndex: {
        void(width)
        var last = -1
        for (var k = 0; k < repeater.count; k++) {
            var it = repeater.itemAt(k)
            if (it && it.hasContent && it.autoShown) last = k
        }
        return last
    }

    // One highlight per row that glides between hovered pills
    property Item hoverSlot: null
    Item {
        parent: slotRow.parent
        x: slotRow.x; y: slotRow.y; z: slotRow.z + 1
        width: slotRow.width; height: slotRow.height
        Rectangle {
            id: hoverGlide
            readonly property Item target: slotRow.hoverSlot
            property real lastX: 0
            property real lastW: 0
            onTargetChanged: if (target) { lastX = target.x; lastW = target.glideW }
            x: target ? target.x : lastX
            width: target ? target.glideW : lastW
            y: Math.round(16 - slotRow.barSlot.root.pillH / 2)
            height: slotRow.barSlot.root.pillH
            radius: slotRow.barSlot.root.pillRadius
            color: Qt.rgba(slotRow.barSlot.root.seal.r, slotRow.barSlot.root.seal.g, slotRow.barSlot.root.seal.b, 0.12)
            opacity: target && !slotRow.barSlot.root.barUnlocked ? 1 : 0
            Behavior on x { enabled: hoverGlide.opacity > 0.05; Anim { kind: "spatialFast" } }
            Behavior on width { enabled: hoverGlide.opacity > 0.05; Anim { kind: "spatialFast" } }
            Behavior on opacity { Anim { kind: "effects"; ms: 160 } }
        }
    }

    Repeater {
        id: repeater
        model: slotRow.rmodel
        delegate: Item {
            id: slot
            required property string gid
            required property int index

            readonly property int pad: slot.gid === "G2" ? slotRow.barSlot.root.wsPillPad : 0
            readonly property bool hasContent: Math.round(ldr.implicitWidth) > 0.5
            readonly property bool hasGapAfter: slotRow.splitsArr ? (index < slotRow.splitsArr.length) : false
            readonly property bool splitAfter: autoShown && hasGapAfter && slotRow.splitsArr[index]
            readonly property real grow: (splitAfter && hasContent && index < slotRow.lastVisibleIndex) ? 16 : 0
            readonly property real cr: pad + Math.round(ldr.implicitWidth)
            readonly property real naturalSlotWidth: Math.round(ldr.implicitWidth) + 2 * pad + grow
            // stage-independent budget width (prevents narrow-stage oscillation)
            readonly property real budgetSlotWidth: Math.round(ldr.implicitWidth) + 2 * pad
                + ((hasGapAfter && slotRow.splitsArr[index] && hasContent) ? 16 : 0)
            readonly property bool autoShown: slotRow.island.groupVisibleAtStage(slot.gid, slotRow.island.narrowStage)
            readonly property real glideW: Math.round(ldr.implicitWidth) + 2 * pad
            readonly property bool glideHover: motion.hovered && autoShown

            onGlideHoverChanged: {
                if (glideHover) slotRow.hoverSlot = slot
                else if (slotRow.hoverSlot === slot) slotRow.hoverSlot = null
            }
            onBudgetSlotWidthChanged: slotRow.island.scheduleNarrowUpdate()

            width: autoShown ? naturalSlotWidth : 0
            height: 32
            visible: hasContent && (autoShown || width > 0.5)
            opacity: autoShown ? 1 : 0
            Behavior on opacity { Anim { kind: "effects"; ms: 140 } }
            Behavior on width { Anim { kind: "size"; ms: 250 } }

            HoverHandler { id: slotHover; enabled: motion.active }
            PillMotion {
                id: motion
                anchors.fill: parent
                externalHover: slotHover.hovered
                active: slotRow.barSlot.root.motionHover && !slotRow.barSlot.root.barUnlocked
                introDelay: 70 + slot.index * 45
            }
            Loader {
                id: ldr
                x: slot.pad
                anchors.verticalCenter: parent.verticalCenter
                sourceComponent: slotRow.reg.registry[slot.gid]
                transformOrigin: slotRow.barSlot.root.barPosition === "bottom" ? Item.Bottom : Item.Top
                scale: motion.scaleFactor
                opacity: ((slotRow.barSlot.dragItem === ldr && slotRow.barSlot.dragActive) ? 0.25 : 1.0) * motion.introOpacity
            }
            Binding {
                target: ldr.item
                property: "detail"
                value: slotRow.details
                when: !!ldr.item && ldr.item.detail !== undefined
            }

            // drag-catcher in unlock mode
            MouseArea {
                anchors.fill: parent
                enabled: slotRow.barSlot.root.barUnlocked && slot.autoShown
                visible: slotRow.barSlot.root.barUnlocked && slot.autoShown
                z: 25; preventStealing: true; cursorShape: Qt.OpenHandCursor
                onPressed: {
                    var p = ldr.mapToItem(null, 0, 0)
                    slotRow.barSlot.beginDrag(
                        ldr, p.x, p.y, Math.round(ldr.implicitWidth), slot.height, slotRow.rmodel, slot.index
                    )
                }
                onPositionChanged: (e) => {
                    if (!slotRow.barSlot.dragging) return
                    var w = mapToItem(null, e.x, e.y)
                    slotRow.barSlot.moveDrag(w.x, w.y)
                }
                onReleased: slotRow.barSlot.endDrag()
                onCanceled: slotRow.barSlot.cancelDrag()
            }

            // drop-target highlight
            Rectangle {
                anchors.fill: parent
                radius: slotRow.barSlot.root.pillRadius
                color: Qt.rgba(slotRow.barSlot.accent.r, slotRow.barSlot.accent.g, slotRow.barSlot.accent.b, 0.18)
                border.color: slotRow.barSlot.accent; border.width: 2; z: 26
                visible: slotRow.barSlot.dragging
                    && slotRow.barSlot.dropModel === slotRow.rmodel && slotRow.barSlot.dropIndex === slot.index
                    && !(slotRow.barSlot.srcModel === slotRow.rmodel && slotRow.barSlot.srcIndex === slot.index)
            }

            // split toggle for the gap AFTER this slot
            Item {
                visible: slot.autoShown && slot.hasGapAfter && slot.index < slotRow.lastVisibleIndex
                width: 14; height: slot.height
                x: (slot.cr + slot.pad + slot.width + 6) / 2 - width / 2
                z: 30
                Text {
                    anchors.centerIn: parent
                    text: slot.splitAfter ? "│" : "•"
                    color: slot.splitAfter ? slotRow.barSlot.root.seal : slotRow.barSlot.root.sumi
                    font.pixelSize: 10; font.family: slotRow.barSlot.root.mono
                    opacity: mkMa.containsMouse ? 0.9 : 0.0
                    Behavior on opacity { Anim { kind: "effects"; ms: 120 } }
                }
                MouseArea {
                    id: mkMa
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: if (slotRow.toggleGap) slotRow.toggleGap(slot.index)
                }
            }
        }
    }
}
