pragma Singleton
pragma ComponentBehavior: Bound
// Ported from dhrruvsharma/shell (quickshell/services/Notification.qml), GPL-3.0-or-later.
// rise: NotificationService.qml at the shell root owns the single D-Bus
// NotificationServer; running a second one here would contend for
// org.freedesktop.Notifications. Keep this singleton as a lightweight stub
// so ext callers (Pet.qml) keep working cleanly.

import Quickshell
import QtQuick

Singleton {
    id: root

    property variant data: []
    property variant popups: []
    property variant history: data

    function removeById(id) {
        const i = data.findIndex(n => n && n.notification && n.notification.id === id);
        if (i >= 0) {
            const next = data.slice();
            next.splice(i, 1);
            data = next;
        }
    }
}
