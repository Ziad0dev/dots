pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import "lock"

ShellRoot {
    id: root
    property bool releasing: false
    property string manualScreenName: ""
    readonly property string username: Quickshell.env("USER") || ""

    // Pick the primary monitor without hardcoding hardware names (matches greeter):
    // 1. User click on a screen (manualScreenName)
    // 2. Largest monitor by pixel area (ties: landscape > origin 0,0 > leftmost)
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

    function runPower(action: string): void {
        Quickshell.execDetached(["systemctl", action])
    }

    LockTheme { id: lockTheme }

    LockContext {
        id: lockContext
        onUnlocked: {
            root.releasing = true
            lock.locked = false
            Qt.quit()
        }
    }

    WlSessionLock {
        id: lock
        locked: true

        onSecureChanged: {
            if (!secure && !root.releasing) {
                console.warn("lock: session lock refused or ended by the compositor, exiting")
                Qt.quit()
            }
        }

        WlSessionLockSurface {
            id: lockWin
            color: lockTheme.bg
            readonly property bool isPrimary: root.primaryScreen === null || screen === root.primaryScreen

            LockSurface {
                id: surface
                anchors.fill: parent
                context: lockContext
                theme: lockTheme
                username: root.username
                interactive: lockWin.isPrimary
                onRequestReboot: root.runPower("reboot")
                onRequestPoweroff: root.runPower("poweroff")
                onRequestFocus: root.manualScreenName = lockWin.screen.name
            }

            Connections {
                target: lockContext
                function onShowFailureChanged(): void {
                    if (lockContext.showFailure && lockWin.isPrimary) {
                        surface.triggerShake()
                        surface.clearAndFocus()
                    }
                }
            }
        }
    }
}
