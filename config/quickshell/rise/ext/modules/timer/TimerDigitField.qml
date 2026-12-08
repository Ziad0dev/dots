pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.ext.colors
import qs.ext.components

ColumnLayout {
    id: fieldRoot

    required property string label
    property int maxValue: 59
    property alias text: input.text

    signal filled

    function focusInput() {
        input.forceActiveFocus()
    }

    spacing: 4

    TextField {
        id: input
        Layout.preferredWidth: 70
        Layout.preferredHeight: 50
        placeholderText: fieldRoot.label
        inputMethodHints: Qt.ImhDigitsOnly
        maximumLength: 2
        horizontalAlignment: Text.AlignHCenter
        font.pixelSize: 22
        font.weight: Font.Light
        font.family: "monospace"
        color: Colors.on_surface
        placeholderTextColor: Colors.outline
        selectByMouse: true
        validator: IntValidator { bottom: 0; top: fieldRoot.maxValue }

        background: Rectangle {
            radius: 10
            color: input.activeFocus
                ? Colors.surface_container_highest
                : Colors.surface_container_low
            border.color: input.activeFocus
                ? Colors.primary
                : input.text.length > 0
                    ? Colors.outline
                    : Colors.outline_variant
            border.width: input.activeFocus ? 2 : (input.text.length > 0 ? 1.5 : 1)

            Behavior on border.color { ColorAnimation { duration: 100 } }
            Behavior on color { ColorAnimation { duration: 100 } }
        }

        MouseArea {
            anchors.fill: parent
            onPressed: (event) => { input.forceActiveFocus(); event.accepted = false }
            cursorShape: Qt.IBeamCursor
        }

        onTextChanged: {
            if (text.length === 2)
                fieldRoot.filled()
        }
    }

    StyledText {
        Layout.alignment: Qt.AlignHCenter
        text: fieldRoot.label
        font.pixelSize: 8
        font.letterSpacing: 2
        font.weight: Font.Medium
        color: input.activeFocus || input.text.length > 0
            ? Colors.primary
            : Colors.outline

        Behavior on color { ColorAnimation { duration: 100 } }
    }
}
