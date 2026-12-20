pragma ComponentBehavior: Bound

import QtQuick

// Minimal Omarchy-style lock surface matching the greetd Quickshell greeter:
// flat theme background, crisp NixOS wordmark, sharp architectural password
// input, and quiet corner controls.
Item {
    id: root

    required property LockContext context
    required property LockTheme theme
    required property string username
    required property bool interactive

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

        Item {
            id: logoBox
            anchors.horizontalCenter: parent.horizontalCenter
            readonly property real logoHeight: 72
            implicitWidth: logoImg.status === Image.Ready && logoImg.implicitHeight > 0
                ? Math.round(logoHeight * (logoImg.implicitWidth / logoImg.implicitHeight))
                : Math.round(logoHeight * 3.37)
            implicitHeight: Math.round(logoHeight)
            width: implicitWidth
            height: implicitHeight

            Image {
                id: logoImg
                anchors.fill: parent
                source: Qt.resolvedUrl("../assets/nixos-logo.png")
                fillMode: Image.PreserveAspectFit
                smooth: true
                mipmap: true
                sourceSize.height: Math.round(logoBox.logoHeight * 2)
                layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software
                layer.smooth: true
                layer.effect: ShaderEffect {
                    property color tintColor: root.theme.fg
                    fragmentShader: Qt.resolvedUrl("../shaders/logo-tint.frag.qsb")
                }
            }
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
                border.color: root.context.showFailure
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
                    enabled: root.interactive && !root.context.unlockInProgress
                    focus: root.interactive
                    inputMethodHints: Qt.ImhSensitiveData

                    onTextChanged: {
                        if (root.interactive) {
                            root.context.currentText = text
                        }
                    }
                    Keys.onReturnPressed: root.context.tryUnlock()
                    Keys.onEnterPressed: root.context.tryUnlock()
                    Keys.onEscapePressed: root.clearAndFocus()

                    Connections {
                        target: root.context
                        function onCurrentTextChanged(): void {
                            if (root.interactive && passwordField.text !== root.context.currentText) {
                                passwordField.text = root.context.currentText
                            }
                        }
                    }

                    Text {
                        anchors.centerIn: parent
                        text: root.context.unlockInProgress ? "unlocking..." : "password"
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
                text: root.context.errorText !== "" ? root.context.errorText : "incorrect password"
                color: root.theme.err
                font.family: root.theme.mono
                font.pixelSize: 12
                textFormat: Text.PlainText
                visible: root.context.showFailure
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
            label: "locked"
            clickable: false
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
            if (root.context) {
                passwordField.text = root.context.currentText
            }
            passwordField.forceActiveFocus()
        }
    }

    Component.onCompleted: {
        if (root.interactive) {
            passwordField.forceActiveFocus()
        }
    }
}
