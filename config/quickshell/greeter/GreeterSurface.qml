pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects

// Minimal Omarchy-inspired login surface matching LockSurface.qml 1-to-1:
// blurred live wallpaper, framed edge rim, pixel-grid NixOS logo, light mono
// clock, glass password pill, and subtle session/power footer.
Item {
    id: root

    required property GreeterTheme theme
    required property string username
    required property string sessionLabel
    required property string statusText
    required property bool authFailed
    required property bool authenticating
    required property bool interactive

    signal submitPassword(string password)
    signal cycleSession()
    signal requestReboot()
    signal requestPoweroff()

    readonly property int frameThickness: 10
    property date now: new Date()
    property string passwordInput: ""

    function clearAndFocus(): void {
        passwordField.text = ""
        root.passwordInput = ""
        if (root.interactive) {
            passwordField.forceActiveFocus()
        }
    }

    function triggerShake(): void {
        shakeAnim.restart()
    }

    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: root.now = new Date()
    }

    Rectangle {
        anchors.fill: parent
        color: root.theme.bg
    }

    Image {
        id: wallpaper
        anchors.fill: parent
        source: root.theme.wallpaper
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: false
        visible: false
    }

    MultiEffect {
        anchors.fill: parent
        source: wallpaper
        visible: wallpaper.status === Image.Ready
        blurEnabled: true
        blur: 0.52
        blurMax: 48
    }

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: root.theme.tint(root.theme.bg, 0.40) }
            GradientStop { position: 1.0; color: root.theme.tint(root.theme.bg, 0.78) }
        }
    }

    component FrameBand: Rectangle {
        required property real inset
        required property real thickness
        property real over: 200
        anchors.fill: parent
        anchors.margins: -over
        color: "transparent"
        border.width: over + inset
        radius: over + thickness
    }

    FrameBand { inset: root.frameThickness + 2; thickness: root.frameThickness; border.color: root.theme.frameEdge }
    FrameBand { inset: root.frameThickness; thickness: root.frameThickness; border.color: root.theme.bg }

    MouseArea {
        anchors.fill: parent
        enabled: root.interactive
        onClicked: passwordField.forceActiveFocus()
    }

    Column {
        id: centreStack
        visible: root.interactive
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -18
        spacing: 24
        width: 360

        NixLogo {
            anchors.horizontalCenter: parent.horizontalCenter
            accentColor: root.theme.accent
            secondaryColor: root.theme.mix(root.theme.accent, root.theme.fg, 0.35)
            cellSize: 3.6
        }

        Column {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 4

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.now.getHours().toString().padStart(2, "0") + ":"
                    + root.now.getMinutes().toString().padStart(2, "0")
                color: root.theme.fg
                font.family: root.theme.mono
                font.pixelSize: 84
                font.weight: Font.Light
                textFormat: Text.PlainText
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Qt.formatDate(root.now, "dddd · d MMMM").toUpperCase()
                color: root.theme.accent
                font.family: root.theme.mono
                font.pixelSize: 13
                font.letterSpacing: 3.5
                textFormat: Text.PlainText
            }
        }

        Rectangle {
            id: loginCard
            anchors.horizontalCenter: parent.horizontalCenter
            width: 340
            height: 52
            radius: 26
            color: root.theme.tint(root.theme.bg, 0.68)
            border.width: 1.5
            border.color: root.authFailed
                ? root.theme.err
                : passwordField.activeFocus
                    ? root.theme.tint(root.theme.accent, 0.80)
                    : root.theme.tint(root.theme.fg, 0.18)

            Behavior on border.color { ColorAnimation { duration: 160 } }

            SequentialAnimation {
                id: shakeAnim
                NumberAnimation { target: loginCard; property: "anchors.horizontalCenterOffset"; to: -10; duration: 45 }
                NumberAnimation { target: loginCard; property: "anchors.horizontalCenterOffset"; to: 10; duration: 45 }
                NumberAnimation { target: loginCard; property: "anchors.horizontalCenterOffset"; to: -6; duration: 40 }
                NumberAnimation { target: loginCard; property: "anchors.horizontalCenterOffset"; to: 6; duration: 40 }
                NumberAnimation { target: loginCard; property: "anchors.horizontalCenterOffset"; to: 0; duration: 40 }
            }

            TextInput {
                id: passwordField
                anchors.fill: parent
                anchors.leftMargin: 24
                anchors.rightMargin: 24
                verticalAlignment: TextInput.AlignVCenter
                horizontalAlignment: TextInput.AlignHCenter
                echoMode: TextInput.Password
                passwordCharacter: "•"
                color: root.theme.fg
                selectionColor: root.theme.tint(root.theme.accent, 0.35)
                font.family: root.theme.mono
                font.pixelSize: 16
                font.letterSpacing: 3
                enabled: root.interactive && !root.authenticating
                focus: root.interactive

                onTextChanged: root.passwordInput = text
                Keys.onReturnPressed: root.submitPassword(text)
                Keys.onEnterPressed: root.submitPassword(text)
                Keys.onTabPressed: root.cycleSession()
                Keys.onEscapePressed: root.clearAndFocus()

                Text {
                    anchors.centerIn: parent
                    text: root.authenticating ? "unlocking..." : root.username
                    color: root.theme.muted
                    font.family: root.theme.mono
                    font.pixelSize: 13
                    font.letterSpacing: 2
                    visible: passwordField.text.length === 0
                    textFormat: Text.PlainText
                }
            }
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 340
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: root.statusText
            color: root.authFailed ? root.theme.err : root.theme.dim
            font.family: root.theme.mono
            font.pixelSize: 12
            textFormat: Text.PlainText
            visible: root.statusText.length > 0
        }
    }

    Row {
        visible: root.interactive
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.margins: root.frameThickness + 20
        spacing: 14

        Rectangle {
            height: 30
            width: sessionTxt.implicitWidth + 24
            radius: 15
            color: root.theme.tint(root.theme.bg, 0.55)
            border.width: 1
            border.color: sessionHover.containsMouse
                ? root.theme.tint(root.theme.accent, 0.70)
                : root.theme.tint(root.theme.fg, 0.14)

            Text {
                id: sessionTxt
                anchors.centerIn: parent
                text: "  " + root.sessionLabel
                color: root.theme.dim
                font.family: root.theme.mono
                font.pixelSize: 12
                textFormat: Text.PlainText
            }

            MouseArea {
                id: sessionHover
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.cycleSession()
            }
        }
    }

    Row {
        visible: root.interactive
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: root.frameThickness + 20
        spacing: 10

        component ActionPill: Rectangle {
            required property string label
            signal triggered()
            height: 30
            width: pillText.implicitWidth + 22
            radius: 15
            color: root.theme.tint(root.theme.bg, 0.55)
            border.width: 1
            border.color: pillArea.containsMouse
                ? root.theme.tint(root.theme.accent, 0.70)
                : root.theme.tint(root.theme.fg, 0.14)

            Text {
                id: pillText
                anchors.centerIn: parent
                text: parent.label
                color: pillArea.containsMouse ? root.theme.fg : root.theme.dim
                font.family: root.theme.mono
                font.pixelSize: 12
                textFormat: Text.PlainText
            }

            MouseArea {
                id: pillArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: parent.triggered()
            }
        }

        ActionPill { label: "reboot"; onTriggered: root.requestReboot() }
        ActionPill { label: "poweroff"; onTriggered: root.requestPoweroff() }
    }

    onInteractiveChanged: {
        if (interactive) {
            passwordField.forceActiveFocus()
        }
    }

    Component.onCompleted: {
        if (root.interactive) {
            passwordField.forceActiveFocus()
        }
    }
}
