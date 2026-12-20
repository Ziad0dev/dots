pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects

// Minimal Omarchy-style login surface: flat theme background, crisp NixOS
// wordmark, sharp architectural password input, and quiet corner controls.
Item {
    id: root

    required property GreeterTheme theme
    required property string username
    required property string sessionLabel
    required property bool hasAltSession
    required property string statusText
    required property bool authFailed
    required property bool authenticating
    required property bool interactive

    signal submitPassword(string password)
    signal cycleSession()
    signal requestReboot()
    signal requestPoweroff()
    signal requestFocus()

    property date now: new Date()

    function clearAndFocus(): void {
        passwordField.text = ""
        if (root.interactive) {
            passwordField.forceActiveFocus()
        }
    }

    function triggerShake(): void {
        shakeAnim.restart()
    }

    Timer {
        interval: 10000
        running: root.interactive
        repeat: true
        triggeredOnStart: true
        onTriggered: root.now = new Date()
    }

    Rectangle {
        anchors.fill: parent
        color: root.theme.bg
    }

    Loader {
        anchors.fill: parent
        active: root.theme.wallpaperEnabled && root.theme.wallpaper !== ""
        sourceComponent: Item {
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
                blur: 0.45
                blurMax: 40
            }

            Rectangle {
                anchors.fill: parent
                visible: wallpaper.status === Image.Ready
                color: root.theme.tint(root.theme.bg, 0.72)
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        onClicked: {
            if (root.interactive) {
                passwordField.forceActiveFocus()
            } else {
                root.requestFocus()
            }
        }
    }

    // Quiet top-right clock & date so the centre stays purely logo + password.
    Text {
        visible: root.interactive
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: 28
        anchors.rightMargin: 32
        text: Qt.formatDateTime(root.now, "HH:mm") + "  ·  "
            + Qt.formatDate(root.now, "ddd d MMM").toLowerCase()
        color: root.theme.muted
        font.family: root.theme.mono
        font.pixelSize: 12
        font.letterSpacing: 1
        textFormat: Text.PlainText
    }

    Column {
        id: centreStack
        visible: root.interactive
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -20
        spacing: 38
        width: 340

        NixLogo {
            anchors.horizontalCenter: parent.horizontalCenter
            logoColor: root.theme.fg
            logoHeight: 72
        }

        Column {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 300
            spacing: 14

            Rectangle {
                id: loginBox
                anchors.horizontalCenter: parent.horizontalCenter
                width: 300
                height: 44
                radius: 4
                color: root.theme.surface
                border.width: 1.5
                border.color: root.authFailed
                    ? root.theme.err
                    : passwordField.activeFocus
                        ? root.theme.accent
                        : root.theme.tint(root.theme.fg, 0.16)

                Behavior on border.color { ColorAnimation { duration: 140 } }

                SequentialAnimation {
                    id: shakeAnim
                    NumberAnimation { target: loginBox; property: "anchors.horizontalCenterOffset"; to: -10; duration: 45 }
                    NumberAnimation { target: loginBox; property: "anchors.horizontalCenterOffset"; to: 10; duration: 45 }
                    NumberAnimation { target: loginBox; property: "anchors.horizontalCenterOffset"; to: -6; duration: 40 }
                    NumberAnimation { target: loginBox; property: "anchors.horizontalCenterOffset"; to: 6; duration: 40 }
                    NumberAnimation { target: loginBox; property: "anchors.horizontalCenterOffset"; to: 0; duration: 40 }
                }

                TextInput {
                    id: passwordField
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    verticalAlignment: TextInput.AlignVCenter
                    horizontalAlignment: TextInput.AlignHCenter
                    echoMode: TextInput.Password
                    passwordCharacter: "•"
                    passwordMaskDelay: 0
                    clip: true
                    color: root.theme.fg
                    selectionColor: root.theme.tint(root.theme.accent, 0.35)
                    font.family: root.theme.mono
                    font.pixelSize: 15
                    font.letterSpacing: 4
                    enabled: root.interactive && !root.authenticating
                    focus: root.interactive
                    inputMethodHints: Qt.ImhSensitiveData

                    Keys.onReturnPressed: root.submitPassword(text)
                    Keys.onEnterPressed: root.submitPassword(text)
                    Keys.onTabPressed: root.cycleSession()
                    Keys.onEscapePressed: root.clearAndFocus()

                    Text {
                        anchors.centerIn: parent
                        text: root.authenticating ? "unlocking..." : "password"
                        color: root.theme.muted
                        font.family: root.theme.mono
                        font.pixelSize: 13
                        font.letterSpacing: 1.5
                        visible: passwordField.text.length === 0
                        textFormat: Text.PlainText
                    }
                }
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 300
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
    }

    component QuietAction: Text {
        id: qa
        required property string label
        property bool clickable: true
        signal triggered()

        text: label
        color: clickable && hover.containsMouse ? root.theme.fg : root.theme.muted
        font.family: root.theme.mono
        font.pixelSize: 12
        font.letterSpacing: 0.8
        textFormat: Text.PlainText

        Behavior on color { ColorAnimation { duration: 120 } }

        MouseArea {
            id: hover
            anchors.fill: parent
            anchors.margins: -8
            enabled: qa.clickable
            hoverEnabled: qa.clickable
            cursorShape: qa.clickable ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: qa.triggered()
        }
    }

    Row {
        visible: root.interactive
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.leftMargin: 32
        anchors.bottomMargin: 26
        spacing: 12

        QuietAction {
            label: root.username
            clickable: false
        }

        Text {
            text: "·"
            color: root.theme.tint(root.theme.fg, 0.22)
            font.family: root.theme.mono
            font.pixelSize: 12
            textFormat: Text.PlainText
        }

        QuietAction {
            label: root.sessionLabel
            clickable: root.hasAltSession
            onTriggered: root.cycleSession()
        }
    }

    Row {
        visible: root.interactive
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.rightMargin: 32
        anchors.bottomMargin: 26
        spacing: 18

        QuietAction { label: "reboot"; onTriggered: root.requestReboot() }
        QuietAction { label: "poweroff"; onTriggered: root.requestPoweroff() }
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
