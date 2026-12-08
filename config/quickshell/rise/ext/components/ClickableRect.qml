pragma ComponentBehavior: Bound

import QtQuick

Rectangle {
    id: root

    property alias hovered: mouse.containsMouse
    property alias pressed: mouse.containsPress
    property alias cursorShape: mouse.cursorShape
    property alias acceptedButtons: mouse.acceptedButtons
    property alias propagateComposedEvents: mouse.propagateComposedEvents
    property bool interactive: true

    signal clicked(MouseEvent mouse)
    signal entered()
    signal exited()

    MouseArea {
        id: mouse
        anchors.fill: parent
        enabled: root.interactive
        hoverEnabled: true
        onClicked: m => root.clicked(m)
        onEntered: root.entered()
        onExited: root.exited()
    }
}
