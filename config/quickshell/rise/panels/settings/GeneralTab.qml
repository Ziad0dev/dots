pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "../.."
import "../../modules"
import "../dash"

Flickable {
    id: tab
    required property Theme root
    required property M3Palette m3

    property bool nightLightOn: false

    contentWidth: width
    contentHeight: col.implicitHeight + 16
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    FileView {
        id: nightLightFlag
        path: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state"))
              + "/dots/indicators/nightlight"
        watchChanges: true
        printErrors: false
        onLoaded: tab.nightLightOn = true
        onLoadFailed: tab.nightLightOn = false
        onFileChanged: reload()
    }

    Column {
        id: col
        width: tab.width
        spacing: 14

        SectionHeader { title: "Desktop" }
        SectionCard {
            ToggleRow {
                label: "Idle inhibitor"
                desc: "Keep the screen awake and prevent idle lock"
                checked: tab.root.idleInhibited
                divider: false
                onToggled: tab.root.idleInhibited = !tab.root.idleInhibited
            }
            ToggleRow {
                label: "Night light"
                desc: "Warm display color temperature for low light"
                checked: tab.nightLightOn
                onToggled: Quickshell.execDetached(["dots-nightlight", "toggle"])
            }
        }

        SectionHeader { title: "Frame" }
        SectionCard {
            ToggleRow {
                label: "Screen frame"
                desc: "Bar as the thick edge of a frame around the screen"
                checked: tab.root.styleFrame
                divider: false
                onToggled: tab.root.styleFrame = !tab.root.styleFrame
            }
            ToggleRow {
                label: "Hover popouts"
                desc: "Hovering a bar widget opens its popout; click pins it"
                checked: tab.root.popoutHover
                onToggled: tab.root.popoutHover = !tab.root.popoutHover
            }
            ToggleRow {
                label: "Frame edge line"
                desc: "Accent rim along the frame's inner edge"
                checked: tab.root.styleFrameEdge
                onToggled: tab.root.styleFrameEdge = !tab.root.styleFrameEdge
            }
            ToggleRow {
                label: "Auto-hide bar"
                desc: "Collapse the bar to the frame edge until hovered"
                checked: tab.root.styleAutoHide
                onToggled: tab.root.styleAutoHide = !tab.root.styleAutoHide
            }
        }

        SectionHeader { title: "Surfaces" }
        SectionCard {
            ToggleRow {
                label: "Frost"
                desc: "Translucent bar and panels over blurred wallpaper"
                checked: tab.root.styleFrost
                divider: false
                onToggled: tab.root.styleFrost = !tab.root.styleFrost
            }
            ToggleRow {
                label: "Shadow"
                desc: "Drop shadows behind cards and frame"
                checked: tab.root.styleShadow
                onToggled: tab.root.styleShadow = !tab.root.styleShadow
            }
            ToggleRow {
                label: "Border"
                desc: "1px outline around pills and panels"
                checked: tab.root.styleBorder
                onToggled: tab.root.styleBorder = !tab.root.styleBorder
            }
            ToggleRow {
                label: "Tonal depth"
                desc: "Lift panel cards a tone above the bar surface"
                checked: tab.root.styleDepth
                onToggled: tab.root.styleDepth = !tab.root.styleDepth
            }
            ToggleRow {
                label: "Desktop clock"
                desc: "Show large clock on the wallpaper"
                checked: tab.root.styleDeskClock
                onToggled: tab.root.styleDeskClock = !tab.root.styleDeskClock
            }
            ToggleRow {
                label: "Desktop visualiser"
                desc: "Audio bars along the bottom of an empty desktop"
                checked: tab.root.styleDeskVisualiser
                onToggled: tab.root.styleDeskVisualiser = !tab.root.styleDeskVisualiser
            }
        }

        SectionHeader { title: "Motion & Units" }
        SectionCard {
            ToggleRow {
                label: "Hover motion"
                desc: "Widgets lift slightly under the pointer"
                checked: tab.root.motionHover
                divider: false
                onToggled: tab.root.motionHover = !tab.root.motionHover
            }
            ToggleRow {
                label: "Rolling digits"
                desc: "Animate numeric readings when they change"
                checked: tab.root.motionDigits
                onToggled: tab.root.motionDigits = !tab.root.motionDigits
            }
            ToggleRow {
                label: "12-hour clock"
                desc: "Use AM/PM format on clock widgets"
                checked: tab.root.clock12h
                onToggled: tab.root.clock12h = !tab.root.clock12h
            }
            ToggleRow {
                label: "Fahrenheit"
                desc: "Display weather temperatures in imperial units"
                checked: tab.root.weatherImperial
                onToggled: tab.root.weatherImperial = !tab.root.weatherImperial
            }
        }
    }

    component SectionHeader: DText {
        required property string title
        leftPadding: 10
        text: title
        color: tab.m3.primary
        font.pointSize: 11
        font.weight: Font.Medium
    }

    component SectionCard: Rectangle {
        default property alias body: inner.data
        width: col.width
        height: inner.implicitHeight
        radius: 18
        color: tab.m3.surfaceContainer
        clip: true
        Column {
            id: inner
            width: parent.width
        }
    }

    component ToggleRow: Item {
        id: row
        required property string label
        property string desc: ""
        property bool checked: false
        property bool divider: true
        signal toggled()

        width: parent ? parent.width : 0
        height: Math.max(56, textCol.implicitHeight + 20)

        Rectangle {
            visible: row.divider
            x: 18
            width: parent.width - 36
            height: 1
            color: tab.m3.outlineVariant
        }

        Column {
            id: textCol
            anchors.left: parent.left
            anchors.leftMargin: 18
            anchors.right: sw.left
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2

            DText {
                width: parent.width
                text: row.label
                color: tab.m3.onSurface
                font.pointSize: 12
            }
            DText {
                width: parent.width
                visible: row.desc !== ""
                text: row.desc
                color: tab.m3.onSurfaceVariant
                font.pointSize: 10
                wrapMode: Text.WordWrap
                elide: Text.ElideNone
            }
        }

        DSwitch {
            id: sw
            anchors.right: parent.right
            anchors.rightMargin: 18
            anchors.verticalCenter: parent.verticalCenter
            dash: tab.m3
            checked: row.checked
            onToggled: row.toggled()
        }
    }
}
