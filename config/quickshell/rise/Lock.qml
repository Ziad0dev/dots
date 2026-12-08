pragma ComponentBehavior: Bound

import Quickshell
import Quickshell.Wayland
import "lock"

ShellRoot {
    id: root
    property bool releasing: false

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
            LockSurface {
                anchors.fill: parent
                context: lockContext
                theme: lockTheme
            }
        }
    }
}
