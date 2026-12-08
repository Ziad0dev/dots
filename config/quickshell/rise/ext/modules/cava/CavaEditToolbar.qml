pragma ComponentBehavior: Bound
import QtQuick
import qs.ext.services as Services
import qs.ext.components
import qs.ext.colors

Card {
    id: toolbarRoot

    required property color resolvedAccent
    signal doneClicked

    radius: 18
    implicitWidth: toolRow.implicitWidth + 24
    implicitHeight: 44

    // Small pill button used in the edit toolbar.
    component ChipBtn: Rectangle {
        id: chip
        property string label: ""
        property bool accent: false
        signal clicked
        implicitWidth: chipText.implicitWidth + 20
        implicitHeight: 30
        radius: 15
        color: chip.accent ? toolbarRoot.resolvedAccent : Colors.surface_container_high
        StyledText {
            id: chipText
            anchors.centerIn: parent
            text: chip.label
            color: chip.accent ? Colors.background : Colors.on_surface
            font.pixelSize: 13
        }
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: chip.clicked()
        }
    }

    // Swatches store a theme-role *token* (not a frozen hex), so the accent
    // follows the wallpaper when matugen rewrites Colors.json.
    component SwatchBtn: Rectangle {
        id: sw
        required property string token
        required property color swatch
        property bool isAuto: false

        width: 22
        height: 22
        radius: 11
        color: sw.swatch
        border.width: Services.CavaWidget.accentColor === sw.token ? 3 : 1
        border.color: Colors.on_surface

        // "A" marks the wallpaper-following Auto swatch.
        StyledText {
            anchors.centerIn: parent
            visible: sw.isAuto
            text: "A"
            font.pixelSize: 12
            font.bold: true
            color: Colors.background
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                Services.CavaWidget.accentColor = sw.token;
                Services.CavaWidget.save();
            }
        }
    }

    Row {
        id: toolRow
        anchors.centerIn: parent
        spacing: 8

        ChipBtn {
            label: Services.CavaWidget.style === 1 ? "Area" : "Bars"
            onClicked: {
                Services.CavaWidget.style = Services.CavaWidget.style === 1 ? 0 : 1;
                Services.CavaWidget.save();
            }
        }
        ChipBtn {
            label: ["Bottom", "Top", "Left", "Right"][Services.CavaWidget.orientation]
            onClicked: {
                Services.CavaWidget.orientation = (Services.CavaWidget.orientation + 1) % 4;
                Services.CavaWidget.save();
            }
        }
        ChipBtn {
            label: Services.CavaWidget.flip ? "Flip: on" : "Flip: off"
            onClicked: {
                Services.CavaWidget.flip = Services.CavaWidget.flip ? 0 : 1;
                Services.CavaWidget.save();
            }
        }
        ChipBtn {
            label: Math.round(Services.CavaWidget.rotation) + "°"
            onClicked: {
                Services.CavaWidget.rotation = 0;
                Services.CavaWidget.save();
            }
        }
        ChipBtn {
            label: "3D " + Math.round(Services.CavaWidget.tiltX) + "/" + Math.round(Services.CavaWidget.tiltY)
            onClicked: {
                Services.CavaWidget.tiltX = 0;
                Services.CavaWidget.tiltY = 0;
                Services.CavaWidget.save();
            }
        }
        ChipBtn {
            label: Services.CavaWidget.bezierEnabled ? "Curve: on" : "Curve: off"
            onClicked: {
                Services.CavaWidget.bezierEnabled = !Services.CavaWidget.bezierEnabled;
                Services.CavaWidget.save();
            }
        }
        // Fit: keep the baseline inside the box and shrink bars into
        // the room above it, instead of cutting them off at the edge.
        ChipBtn {
            visible: Services.CavaWidget.bezierEnabled
            label: Services.CavaWidget.bezierFit ? "Fit: on" : "Fit: off"
            onClicked: {
                Services.CavaWidget.bezierFit = !Services.CavaWidget.bezierFit;
                Services.CavaWidget.save();
            }
        }
        ChipBtn {
            visible: Services.CavaWidget.bezierEnabled
            label: "Reset curve"
            onClicked: Services.CavaWidget.resetBezier()
        }

        Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6

            SwatchBtn { token: ""; swatch: Colors.primary; isAuto: true }
            SwatchBtn { token: "@secondary"; swatch: Colors.secondary }
            SwatchBtn { token: "@tertiary"; swatch: Colors.tertiary }
            SwatchBtn { token: "@error"; swatch: Colors.error }
            SwatchBtn { token: "@on_surface"; swatch: Colors.on_surface }
        }

        ChipBtn {
            label: "Done"
            accent: true
            onClicked: toolbarRoot.doneClicked()
        }
    }
}
