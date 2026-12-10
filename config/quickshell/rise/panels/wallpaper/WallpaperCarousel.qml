pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import "../.."
import "../../modules"

// Skewed-slice Carousel view (floats over the live desktop with no scrim).
// Supports Wallpaper, Theme, Screenshots, Videos, and Wallhaven via WallpaperSource.
Item {
    id: carouselRoot
    required property Theme root
    required property WallpaperSource source
    required property string mode
    signal closeRequested()

    property int selectedIndex: 0
    property string filterText: ""

    readonly property int expandedW: 768
    readonly property int expandedH: 432
    readonly property int sliceW: 108
    readonly property int sliceH: 390
    readonly property int sliceGap: -30
    readonly property int skew: 28

    readonly property int totalCount: carouselRoot.source.visibleItems.count
    readonly property int winRadius: 9
    readonly property int winStart: Math.max(0, Math.min(carouselRoot.selectedIndex - winRadius, Math.max(0, totalCount - (2 * winRadius + 1))))
    readonly property int winCount: Math.min(totalCount, 2 * winRadius + 1)

    function absForSlot(slot: int): int {
        const n = carouselRoot.winCount
        if (n <= 0) return -1
        const s = carouselRoot.winStart
        return s + ((slot - s) % n + n) % n
    }

    readonly property color selBorder: carouselRoot.root.seal
    readonly property color unselBorder: Qt.rgba(carouselRoot.root.ink.r, carouselRoot.root.ink.g, carouselRoot.root.ink.b, 0.24)
    readonly property color dimColor: carouselRoot.root.paper
    readonly property color footerText: carouselRoot.readableAccent(carouselRoot.root.seal)
    readonly property color footerDim: Qt.rgba(footerText.r, footerText.g, footerText.b, 0.72)

    function luma(c: color): real { return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b }
    function readableAccent(c: color): color {
        const y = luma(c)
        if (y < 0.30) return Qt.lighter(c, 2.05)
        if (y < 0.42) return Qt.lighter(c, 1.55)
        if (y > 0.82) return Qt.darker(c, 1.45)
        return c
    }

    function clampSelection(): void {
        if (carouselRoot.totalCount <= 0) carouselRoot.selectedIndex = 0
        else if (carouselRoot.selectedIndex >= carouselRoot.totalCount) carouselRoot.selectedIndex = carouselRoot.totalCount - 1
        else if (carouselRoot.selectedIndex < 0) carouselRoot.selectedIndex = 0
    }

    function stepSelection(delta: int): void {
        if (carouselRoot.totalCount <= 0) return
        carouselRoot.selectedIndex = Math.max(0, Math.min(carouselRoot.totalCount - 1, carouselRoot.selectedIndex + delta))
    }

    function activateSelected(): void {
        if (carouselRoot.totalCount <= 0) return
        const row = carouselRoot.source.visibleItems.get(carouselRoot.selectedIndex)
        if (!row) return
        carouselRoot.source.activateItem(row.itemId, row.title, row.path, row.fullUrl)
        carouselRoot.closeRequested()
    }

    function currentTitle(): string {
        if (carouselRoot.totalCount <= 0)
            return carouselRoot.source.phase === "loading" ? "Loading…" : (carouselRoot.filterText !== "" ? "No matches" : "Nothing found")
        const row = carouselRoot.source.visibleItems.get(carouselRoot.selectedIndex)
        return row ? row.title : ""
    }

    function sliceOffsetX(rel: int): real {
        if (rel === 0) return -carouselRoot.expandedW / 2
        const step = carouselRoot.sliceW + carouselRoot.sliceGap
        if (rel > 0) return carouselRoot.expandedW / 2 + carouselRoot.sliceGap + (rel - 1) * step
        return -carouselRoot.expandedW / 2 - carouselRoot.sliceGap - carouselRoot.sliceW + (rel + 1) * step
    }

    onTotalCountChanged: clampSelection()
    onModeChanged: {
        carouselRoot.filterText = ""
        carouselRoot.selectedIndex = 0
    }
    onFilterTextChanged: filterDebounce.restart()

    Timer {
        id: filterDebounce
        interval: 220
        onTriggered: {
            if (carouselRoot.mode === "wallhaven") carouselRoot.source.reload("wallhaven", carouselRoot.filterText)
            else carouselRoot.source.applyFilter(carouselRoot.filterText)
            carouselRoot.selectedIndex = 0
        }
    }

    MouseArea {
        anchors.fill: parent
        onClicked: carouselRoot.closeRequested()
        property real wheelAcc: 0
        onWheel: function(wheel) {
            const d = wheel.angleDelta.y
            if (d === 0) return
            if ((d > 0) !== (wheelAcc >= 0)) wheelAcc = 0
            wheelAcc += d
            while (wheelAcc >= 120) { wheelAcc -= 120; carouselRoot.stepSelection(-1) }
            while (wheelAcc <= -120) { wheelAcc += 120; carouselRoot.stepSelection(1) }
        }
    }

    Item {
        id: stage
        anchors.centerIn: parent
        width: parent.width
        height: carouselRoot.expandedH

        Repeater {
            model: carouselRoot.winCount
            delegate: Item {
                id: slice
                required property int index
                readonly property int absIdx: carouselRoot.absForSlot(slice.index)
                readonly property int rel: slice.absIdx - carouselRoot.selectedIndex
                readonly property bool selected: slice.rel === 0
                readonly property bool onScreen: slice.absIdx >= 0 && Math.abs(slice.rel) <= 7
                readonly property string itemTitle: (slice.absIdx >= 0 && slice.absIdx < carouselRoot.totalCount) ? carouselRoot.source.visibleItems.get(slice.absIdx).title : ""
                readonly property string itemThumb: (slice.absIdx >= 0 && slice.absIdx < carouselRoot.totalCount) ? carouselRoot.source.visibleItems.get(slice.absIdx).thumb : ""
                readonly property real sk: slice.selected ? 0 : carouselRoot.skew

                x: stage.width / 2 + carouselRoot.sliceOffsetX(slice.rel)
                y: (stage.height - height) / 2
                width: slice.selected ? carouselRoot.expandedW : carouselRoot.sliceW
                height: slice.selected ? carouselRoot.expandedH : carouselRoot.sliceH
                z: slice.selected ? 200 : (100 - Math.abs(slice.rel))
                visible: slice.onScreen
                opacity: slice.onScreen ? 1 : 0

                Behavior on x { enabled: slice.onScreen; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                Behavior on width { enabled: slice.onScreen; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                Behavior on height { enabled: slice.onScreen; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                Shape {
                    id: maskShape
                    anchors.fill: parent
                    visible: false
                    layer.enabled: slice.onScreen
                    layer.smooth: true
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        fillColor: "white"
                        strokeColor: "transparent"
                        startX: slice.sk; startY: 0
                        PathLine { x: slice.width; y: 0 }
                        PathLine { x: slice.width - slice.sk; y: slice.height }
                        PathLine { x: 0; y: slice.height }
                        PathLine { x: slice.sk; y: 0 }
                    }
                }

                Item {
                    anchors.fill: parent
                    layer.enabled: slice.onScreen
                    layer.effect: MultiEffect {
                        maskEnabled: true
                        maskSource: maskShape
                        maskThresholdMin: 0.3
                        maskSpreadAtMin: 0.3
                    }

                    Rectangle {
                        anchors.fill: parent
                        color: carouselRoot.root.cardFill
                    }

                    Image {
                        anchors.fill: parent
                        source: slice.onScreen ? slice.itemThumb : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: true
                        smooth: true
                        retainWhileLoading: true
                        sourceSize.width: 512
                        sourceSize.height: 512
                    }

                    Text {
                        visible: slice.itemThumb === ""
                        anchors.centerIn: parent
                        width: parent.width - 16
                        text: slice.itemTitle
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        horizontalAlignment: Text.AlignHCenter
                        color: carouselRoot.root.ink
                        font.family: carouselRoot.root.mono
                        font.pixelSize: slice.selected ? 18 : 11
                    }

                    Rectangle {
                        anchors.fill: parent
                        color: Qt.rgba(carouselRoot.dimColor.r, carouselRoot.dimColor.g, carouselRoot.dimColor.b, slice.selected ? 0 : 0.42)
                        Behavior on color { CAnim { ms: 180 } }
                    }
                }

                Shape {
                    anchors.fill: parent
                    antialiasing: true
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: slice.selected ? carouselRoot.selBorder : carouselRoot.unselBorder
                        strokeWidth: slice.selected ? 3 : 1
                        Behavior on strokeColor { CAnim { ms: 150 } }
                        startX: slice.sk; startY: 0
                        PathLine { x: slice.width; y: 0 }
                        PathLine { x: slice.width - slice.sk; y: slice.height }
                        PathLine { x: 0; y: slice.height }
                        PathLine { x: slice.sk; y: 0 }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (slice.selected) carouselRoot.activateSelected()
                        else carouselRoot.selectedIndex = slice.absIdx
                    }
                }
            }
        }
    }

    Column {
        z: 500
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: stage.bottom
        anchors.topMargin: 18
        width: carouselRoot.root.evenW(Math.min(carouselRoot.expandedW + 96, Math.max(320, parent.width - 48)))
        spacing: 5

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width
            textFormat: Text.PlainText
            text: carouselRoot.currentTitle()
            color: carouselRoot.footerText
            renderType: Text.NativeRendering
            font.family: carouselRoot.root.mono
            font.pixelSize: 28
            font.weight: Font.DemiBold
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
        }

        Text {
            visible: carouselRoot.filterText.length > 0
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width
            textFormat: Text.PlainText
            text: "/" + carouselRoot.filterText
            color: carouselRoot.footerText
            opacity: 0.92
            renderType: Text.NativeRendering
            font.family: carouselRoot.root.mono
            font.pixelSize: 15
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width
            text: "← → navigate   Enter apply   Tab mode   Esc cancel   type to filter"
            textFormat: Text.PlainText
            color: carouselRoot.footerDim
            renderType: Text.NativeRendering
            font.family: carouselRoot.root.mono
            font.pixelSize: 11
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
        }
    }
}
