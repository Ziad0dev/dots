pragma ComponentBehavior: Bound

import QtQuick
import qs.ext.colors

Text {
    color: Colors.on_surface
    textFormat: Text.PlainText
    property bool heading: false
    Component.onCompleted: heading = font.pixelSize >= 19
    font.family: Qt.application.font.family
    font.weight: heading ? Font.Medium : Font.Normal
}
