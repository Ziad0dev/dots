pragma ComponentBehavior: Bound

import QtQuick

// The dashboard's colour roles (Material 3 names, so every dash/ component and
// tab keeps working). Default: grimoire (black vellum, bone ink, blood red).
// When the Liquid Glass ("acrylic") desktop theme is active, switches cleanly
// to smoked translucent glass, crisp neutral white ink, and frosted glass rims.
QtObject {
    id: m3
    required property QtObject root

    function tint(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }
    function mix(a, b, t) { return Qt.tint(a, Qt.rgba(b.r, b.g, b.b, t)) }

    readonly property bool glass: !!root.liquidGlass
    readonly property color blood: root.windowBorder
    // blood lifted until it reads on black
    readonly property color bloodText: Qt.lighter(blood, 1.35)
    readonly property color bone: glass ? root.ink : mix(root.ink, Qt.rgba(0.86, 0.80, 0.70, 1), 0.35)
    // muted text: clean silver in Liquid Glass, dim bone in grimoire
    readonly property color ash: glass ? tint(root.ink, 0.64) : mix(bone, root.paper, 0.3)
    // smoked translucent glass in Liquid Glass (Hyprland blurs dots-dashboard),
    // near-opaque vellum otherwise
    readonly property color sheet: glass
        ? Qt.rgba(root.paper.r, root.paper.g, root.paper.b, 0.58)
        : Qt.rgba(root.paper.r, root.paper.g, root.paper.b, 0.93)

    readonly property color primary: bloodText
    readonly property color secondary: bone
    readonly property color tertiary: mix(blood, root.paper, 0.15)
    readonly property color error: root.color01
    // The text on primary / the containers is `inkOn…`, not M3's `on…`: QML
    // never sets a property `onX` while a property `x` exists (onPrimary beside
    // primary stayed black, which made unselected chips and the current
    // settings tab unreadable).
    readonly property color inkOnPrimary: root.paper
    readonly property color onSurface: bone
    readonly property color onSurfaceVariant: ash
    readonly property color outline: glass ? Qt.rgba(1, 1, 1, 0.22) : tint(bone, 0.45)
    readonly property color outlineVariant: glass ? Qt.rgba(1, 1, 1, 0.12) : tint(blood, 0.38)
    readonly property color surfaceContainer: glass ? Qt.rgba(1, 1, 1, 0.05) : tint(blood, 0.035)
    readonly property color surfaceContainerHigh: glass ? Qt.rgba(1, 1, 1, 0.09) : tint(blood, 0.07)
    readonly property color surfaceContainerHighest: glass ? Qt.rgba(1, 1, 1, 0.14) : tint(blood, 0.11)
    readonly property color primaryContainer: glass ? tint(blood, 0.26) : tint(blood, 0.32)
    readonly property color secondaryContainer: glass ? Qt.rgba(1, 1, 1, 0.10) : tint(blood, 0.13)
    readonly property color tertiaryContainer: glass ? Qt.rgba(1, 1, 1, 0.14) : tint(blood, 0.2)
    readonly property color inkOnPrimaryContainer: bone
    readonly property color inkOnSecondaryContainer: bone
    readonly property color inkOnTertiaryContainer: bloodText
}
