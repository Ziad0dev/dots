pragma ComponentBehavior: Bound

import QtQuick

// Blackletter (Grenze Gotisch, loaded by Theme from assets/fonts).
Text {
    font.family: "Grenze Gotisch"
    font.pointSize: 14
    font.weight: Font.Medium
    color: "white"
    renderType: Text.NativeRendering
    textFormat: Text.PlainText
    elide: Text.ElideRight
}
