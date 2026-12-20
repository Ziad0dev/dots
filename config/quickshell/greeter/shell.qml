pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Greetd

// Greetd Quickshell greeter entrypoint.
ShellRoot {
    id: root

    readonly property string defaultUser: Quickshell.env("DOTS_GREETER_USER") || "ziad0dev"
    readonly property string primaryCmd: Quickshell.env("DOTS_GREETER_CMD") || "start-hyprland"
    readonly property string primaryLabel: Quickshell.env("DOTS_GREETER_LABEL") || "Hyprland"
    readonly property string altCmd: Quickshell.env("DOTS_GREETER_ALT_CMD") || ""
    readonly property string altLabel: Quickshell.env("DOTS_GREETER_ALT_LABEL") || ""
    readonly property string envOutput: Quickshell.env("DOTS_GREETER_OUTPUT") || ""

    property int sessionIndex: 0
    property string manualScreenName: ""
    property string pendingPassword: ""
    property string statusText: ""
    property bool authFailed: false
    property bool authenticating: false
    property bool awaitingResponse: false

    readonly property string currentLabel: sessionIndex === 1 && altLabel.length > 0 ? altLabel : primaryLabel
    readonly property string currentCmd: sessionIndex === 1 && altCmd.length > 0 ? altCmd : primaryCmd
    readonly property string preferredOutput: envOutput.length > 0 ? envOutput : greeterTheme.output

    // Pick the primary monitor without hardcoding hardware names:
    // 1. User click on a screen (manualScreenName)
    // 2. Optional runtime override (DOTS_GREETER_OUTPUT or greeter.json `output`)
    // 3. Largest monitor by pixel area (ties: landscape > origin 0,0 > leftmost)
    readonly property ShellScreen primaryScreen: {
        const screens = Quickshell.screens
        if (screens.length === 0)
            return null
        if (manualScreenName.length > 0) {
            for (let i = 0; i < screens.length; i++) {
                if (screens[i].name === manualScreenName)
                    return screens[i]
            }
        }
        if (preferredOutput.length > 0) {
            for (let i = 0; i < screens.length; i++) {
                if (screens[i].name === preferredOutput)
                    return screens[i]
            }
        }
        let best = screens[0]
        for (let i = 1; i < screens.length; i++) {
            const s = screens[i]
            const bestArea = best.width * best.height
            const area = s.width * s.height
            if (area !== bestArea) {
                if (area > bestArea)
                    best = s
                continue
            }
            const bestLand = best.width >= best.height
            const land = s.width >= s.height
            if (land !== bestLand) {
                if (land)
                    best = s
                continue
            }
            const bestOrigin = best.x === 0 && best.y === 0
            const origin = s.x === 0 && s.y === 0
            if (origin !== bestOrigin) {
                if (origin)
                    best = s
                continue
            }
            if (s.x < best.x)
                best = s
        }
        return best
    }

    GreeterTheme { id: greeterTheme }

    function cycleSession(): void {
        if (altCmd.length > 0) {
            sessionIndex = (sessionIndex + 1) % 2
        }
    }

    function _sendPending(): void {
        const pw = pendingPassword
        pendingPassword = ""
        awaitingResponse = false
        Greetd.respond(pw)
    }

    function submit(password: string): void {
        if (authenticating || password.length === 0 || !Greetd.available) {
            return
        }
        authenticating = true
        authFailed = false
        statusText = ""
        pendingPassword = password
        if (awaitingResponse) {
            _sendPending()
            return
        }
        if (Greetd.state === GreetdState.Inactive) {
            Greetd.createSession(defaultUser)
        }
    }

    function runPower(action: string): void {
        Quickshell.execDetached(["systemctl", action])
    }

    Connections {
        target: Greetd

        function onAuthMessage(message: string, error: bool, responseRequired: bool, echoResponse: bool): void {
            if (!responseRequired) {
                if (message.length > 0) {
                    root.statusText = message
                }
                Greetd.respond("")
                return
            }
            if (root.pendingPassword.length > 0) {
                root._sendPending()
                return
            }
            root.awaitingResponse = true
            if (error && message.length > 0) {
                root.statusText = message
            }
        }

        function onReadyToLaunch(): void {
            root.authenticating = true
            root.awaitingResponse = false
            root.statusText = ""
            Greetd.launch([root.currentCmd], [], true)
        }

        function onAuthFailure(message: string): void {
            root.authenticating = false
            root.awaitingResponse = false
            root.authFailed = true
            root.pendingPassword = ""
            root.statusText = message.length > 0 ? message : "authentication failed"
            if (Greetd.available) {
                Greetd.createSession(root.defaultUser)
            }
        }

        function onError(err: string): void {
            root.authenticating = false
            root.awaitingResponse = false
            root.authFailed = true
            root.pendingPassword = ""
            root.statusText = err
            if (Greetd.available && Greetd.state !== GreetdState.Inactive) {
                Greetd.cancelSession()
            }
        }
    }

    Component.onCompleted: {
        if (Greetd.available && Greetd.state === GreetdState.Inactive) {
            Greetd.createSession(defaultUser)
        }
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: win
            required property ShellScreen modelData
            screen: modelData
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: isPrimary ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            WlrLayershell.namespace: "dots-greeter"
            color: greeterTheme.bg

            readonly property bool isPrimary: root.primaryScreen === null || modelData === root.primaryScreen

            GreeterSurface {
                id: surface
                anchors.fill: parent
                theme: greeterTheme
                username: root.defaultUser
                sessionLabel: root.currentLabel
                hasAltSession: root.altCmd.length > 0
                statusText: root.statusText
                authFailed: root.authFailed
                authenticating: root.authenticating
                interactive: win.isPrimary
                onSubmitPassword: password => root.submit(password)
                onCycleSession: root.cycleSession()
                onRequestReboot: root.runPower("reboot")
                onRequestPoweroff: root.runPower("poweroff")
                onRequestFocus: root.manualScreenName = win.modelData.name
            }

            Connections {
                target: root
                function onAuthFailedChanged(): void {
                    if (root.authFailed && win.isPrimary) {
                        surface.triggerShake()
                        surface.clearAndFocus()
                    }
                }
            }
        }
    }
}
