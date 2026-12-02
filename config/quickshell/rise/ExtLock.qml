pragma ComponentBehavior: Bound
// Ported from dhrruvsharma/shell (quickshell/Lock.qml), GPL-3.0-or-later.
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.ext.modules.lock
import qs.ext.services as Services

// Lock screen, run as its own instance:
//   loginctl lock-session
//
// 1. Grabs every screen first (ScreenCapture), so each lock surface can start
//    on a frame identical to the desktop.
// 2. Picks the theme (the desktop theme's matching one if it asks for it,
//    else services/LockScreen.qml: the active one, or a random one from the
//    active set in shuffle mode) and engages the session lock. Each
//    monitor gets that theme through ThemeHost; LockContext holds the shared
//    state and talks to PAM.
// 3. When PAM accepts the password and the reward/outro has played,
//    LockContext emits `released`: drop the lock and quit.
//
// Locking never waits more than ~450 ms: without a capture a theme fades in
// from black, without loaded settings the default theme is used.
ShellRoot {
    id: root

    property bool engaged: false
    property bool releasing: false
    property string themeId: ""
    readonly property bool settingsReady: Services.LockScreen.ready && Services.DesktopTheme.ready

    function maybeEngage() {
        if (!settingsReady)
            return;
        if (!engaged) {
            engage();
            return;
        }
        // If the 450ms safety timer fired before settings finished loading,
        // swap to the chosen theme once it arrives. Configure lockCtx before
        // updating themeId so newly loaded surfaces see the theme's timings
        // and ambient flag from the start.
        const wanted = Services.DesktopTheme.lockTheme || Services.LockScreen.pick();
        if (wanted && wanted !== themeId) {
            Services.LockScreen.remember(wanted);
            lockCtx.configure(Services.LockScreen.theme(wanted));
            themeId = wanted;
        }
    }

    function engage() {
        if (engaged)
            return;
        // Pick and configure the theme before setting `engaged`, so every
        // WlSessionLockSurface's Loader instantiates ThemeHost with the chosen
        // themeId instead of "" (which falls back to defaultTheme).
        themeId = Services.DesktopTheme.lockTheme || Services.LockScreen.pick();
        Services.LockScreen.remember(themeId);
        lockCtx.configure(Services.LockScreen.theme(themeId));
        lockCtx.begin();
        engaged = true;
    }

    function release() {
        if (releasing)
            return;
        releasing = true;
        sessionLock.locked = false;
        quitTimer.start();
    }

    onSettingsReadyChanged: maybeEngage()
    Component.onCompleted: maybeEngage()

    // Hard cap: show the default theme if settings haven't finished loading.
    Timer {
        interval: 450
        running: !root.engaged
        onTriggered: root.engage()
    }

    Timer {
        id: quitTimer
        interval: 150
        onTriggered: Qt.quit()
    }

    LockContext {
        id: lockCtx
        onReleased: root.release()
    }

    WlSessionLock {
        id: sessionLock
        // Engage the Wayland session lock immediately so there is no
        // pre-lock window (e.g. during suspend) where the desktop stays unlocked.
        locked: true

        // `secure` follows the compositor: true once every screen is covered,
        // false if it refuses the lock (another locker holds it) or ends it.
        // Then there's nothing left to guard. (`locked` can't be watched for
        // this: Quickshell doesn't notify it when the compositor unlocks.)
        onSecureChanged: {
            if (!secure && !root.releasing) {
                console.warn("lock: session lock refused or ended by the compositor, exiting");
                Qt.quit();
            }
        }

        WlSessionLockSurface {
            id: lockSurface
            color: "black"

            Loader {
                anchors.fill: parent
                active: root.engaged
                sourceComponent: ThemeHost {
                    ctx: lockCtx
                    themeId: root.themeId
                    shot: ""
                    shown: lockSurface.visible
                }
            }
        }
    }
}
