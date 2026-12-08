pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io

// Samples rx/tx byte rates from /proc/net/dev every second while watchTraffic is true.
QtObject {
    id: trafficRoot

    property bool watchTraffic: false
    property string wifiDevice: ""

    property real rxRate: 0
    property real txRate: 0
    property list<real> rxHistory: []
    property list<real> txHistory: []

    property double _lastTime: 0
    property real _lastRx: 0
    property real _lastTx: 0

    readonly property Timer _pollTimer: Timer {
        interval: 1000
        running: trafficRoot.watchTraffic && trafficRoot.wifiDevice !== ""
        repeat: true
        triggeredOnStart: true
        onTriggered: trafficFile.reload()
        onRunningChanged: {
            if (running)
                return;
            trafficRoot._lastTime = 0;
            trafficRoot._lastRx = 0;
            trafficRoot._lastTx = 0;
            trafficRoot.rxRate = 0;
            trafficRoot.txRate = 0;
            trafficRoot.rxHistory = [];
            trafficRoot.txHistory = [];
        }
    }

    // "  wlo1: rx_bytes rx_packets … (8 receive fields) tx_bytes …"
    readonly property FileView _trafficFile: FileView {
        id: trafficFile
        path: "/proc/net/dev"
        onLoaded: {
            const prefix = trafficRoot.wifiDevice + ":";
            const line = text().split("\n").find(l => l.trim().startsWith(prefix));
            if (!line)
                return;
            const f = line.slice(line.indexOf(":") + 1).trim().split(/\s+/);
            const now = Date.now();
            const rx = parseFloat(f[0]) || 0;
            const tx = parseFloat(f[8]) || 0;
            if (trafficRoot._lastTime > 0 && now > trafficRoot._lastTime && trafficRoot.watchTraffic) {
                const dt = now - trafficRoot._lastTime;
                trafficRoot.rxRate = Math.max(0, (rx - trafficRoot._lastRx) * 1000 / dt);
                trafficRoot.txRate = Math.max(0, (tx - trafficRoot._lastTx) * 1000 / dt);
                trafficRoot.rxHistory = trafficRoot.rxHistory.concat([trafficRoot.rxRate]).slice(-60);
                trafficRoot.txHistory = trafficRoot.txHistory.concat([trafficRoot.txRate]).slice(-60);
            }
            trafficRoot._lastTime = now;
            trafficRoot._lastRx = rx;
            trafficRoot._lastTx = tx;
        }
    }
}
