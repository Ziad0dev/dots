pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects

Rectangle {
    id: card

    required property color cBg
    required property color cFg
    required property color cAccent
    required property color cError
    required property color cWarn
    required property color cDim
    required property color cMuted
    required property color cSurface
    required property string uiFont
    required property string logo
    required property date now
    required property bool busy
    required property bool failed
    required property string message
    required property string userName

    property alias passwordText: pw.text

    signal loginRequested
    signal passwordEdited

    function alpha(c, a) {
        return Qt.rgba(c.r, c.g, c.b, a)
    }

    function focusPassword() {
        pw.forceActiveFocus()
    }

    function clearAndFocus() {
        pw.text = ""
        pw.forceActiveFocus()
    }

    width: 520
    height: 520
    radius: 26
    color: alpha(card.cBg, 0.85)
    border.width: 2
    border.color: alpha(card.cAccent, 0.35)

    Column {
        anchors.centerIn: parent
        width: parent.width
        spacing: 0

        Image {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: card.logo !== ""
            source: card.logo
            sourceSize.height: 118
            fillMode: Image.PreserveAspectFit
            smooth: true
            // the logo is baked white so it follows the live accent
            layer.enabled: true
            layer.effect: MultiEffect {
                colorization: 1.0
                colorizationColor: card.cAccent
            }
        }

        Item {
            width: 1
            height: card.logo !== "" ? 22 : 0
        }

        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 0

            Text {
                text: Qt.formatDateTime(card.now, "HH")
                color: card.cFg
                font.family: card.uiFont
                font.pixelSize: 84
                font.weight: Font.Black
            }

            Text {
                text: Qt.formatDateTime(card.now, ":mm")
                color: card.cAccent
                font.family: card.uiFont
                font.pixelSize: 84
                font.weight: Font.ExtraLight
            }
        }

        Item {
            width: 1
            height: 12
        }

        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 300
            height: 2
            radius: 1
            color: card.alpha(card.cAccent, 0.6)
        }

        Item {
            width: 1
            height: 14
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Qt.formatDateTime(card.now, "dddd, dd MMMM")
            color: card.cDim
            font.family: card.uiFont
            font.pixelSize: 15
        }

        Item {
            width: 1
            height: 28
        }

        Rectangle {
            id: field
            anchors.horizontalCenter: parent.horizontalCenter
            width: 300
            height: 46
            radius: 12
            color: card.cSurface
            border.width: 2
            border.color: card.failed ? card.cError
                                      : capsOn ? card.cWarn
                                               : pw.activeFocus ? card.cAccent
                                                                : card.alpha(card.cMuted, 0.6)

            readonly property bool capsOn: typeof keyboard !== "undefined" && keyboard.capsLock

            Behavior on border.color {
                ColorAnimation {
                    duration: 120
                }
            }

            TextInput {
                id: pw
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                verticalAlignment: TextInput.AlignVCenter
                horizontalAlignment: TextInput.AlignHCenter
                echoMode: TextInput.Password
                passwordCharacter: "\u2022"
                passwordMaskDelay: 0
                clip: true
                enabled: !card.busy
                color: card.cFg
                font.family: card.uiFont
                font.pixelSize: 15
                selectByMouse: true
                onAccepted: card.loginRequested()
                onTextChanged: card.passwordEdited()
                Keys.onEscapePressed: text = ""
            }

            Text {
                anchors.centerIn: parent
                visible: pw.text.length === 0
                text: card.userName
                color: card.cMuted
                font.family: card.uiFont
                font.pixelSize: 15
            }
        }

        Item {
            width: 1
            height: 14
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: card.busy ? "…" : field.capsOn ? "caps lock" : card.message
            color: card.failed ? card.cError : field.capsOn ? card.cWarn : card.cMuted
            font.family: card.uiFont
            font.pixelSize: 12
        }
    }
}
