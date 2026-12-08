pragma Singleton
pragma ComponentBehavior: Bound
// Ported from dhrruvsharma/shell (quickshell/services/Network.qml), GPL-3.0-or-later.
import Quickshell
import Quickshell.Io
import QtQuick

// Wi-Fi and wired connections through nmcli. `connections` holds one entry
// per SSID (the access point in use, else its strongest) plus the wired and
// tethered profiles; `accessPoints` is every radio nmcli hears, hidden ones
// included, which the network panel sets out on its fan.
Singleton {
    id: root

    readonly property list<Connection> connections: []
    property list<string> savedNetworks: []
    readonly property Connection active: connections.find(c => c.active) ?? null
    // Every access point in the last scan: { ssid, bssid, signal, frequency,
    // band ("2.4" | "5" | "6"), channel, bandwidth (MHz), rate (Mbit/s),
    // security, device, active, saved }. Hidden networks have no ssid.
    property variant accessPoints: []

    property bool wifiEnabled: true
    readonly property bool scanning: scanner.scanning
    readonly property bool connecting: connectProc.running
    // When the last scan finished (ms since the epoch); 0 before the first.
    property real lastScan: 0

    property string lastNetworkAttempt: ""
    // the band asked for in the last attempt ("" if NetworkManager chose)
    property string lastBandAttempt: ""
    property string lastErrorMessage: ""
    property string message: ""
    // a profile just made on one access point, to be let go of it once up
    property string _unpin: ""

    // The Wi-Fi interface in use, and its IPv4 address and gateway.
    readonly property string wifiDevice: accessPoints.find(a => a.active)?.device ?? ""
    property string ipAddress: ""
    property string gateway: ""

    // Bytes a second through wifiDevice, sampled every second while
    // `watchTraffic` is set (the network panel, while it shows them), and
    // the last minute of samples, oldest first.
    property alias watchTraffic: traffic.watchTraffic
    readonly property real rxRate: traffic.rxRate
    readonly property real txRate: traffic.txRate
    readonly property list<real> rxHistory: traffic.rxHistory
    readonly property list<real> txHistory: traffic.txHistory

    readonly property string icon: {
        if (!active) return "󰤭";
        if (active.type === "ethernet") return "󰈀";

        if (active.strength >= 75) return "󰤨";
        else if (active.strength >= 50) return "󰤥";
        else if (active.strength >= 25) return "󰤢";
        else return "󰤟";
    }

    readonly property string wifiLabel: {
        const activeWifi = connections.find(c => c.active && c.type === "wifi");
        return activeWifi ? activeWifi.name : "Wi-Fi";
    }

    readonly property string wifiStatus: {
        const activeWifi = connections.find(c => c.active && c.type === "wifi");
        if (activeWifi) return "Connected";
        return wifiEnabled ? "On" : "Off";
    }

    readonly property string label: active ? active.name : "Wi-Fi"

    readonly property string status: {
        if (active) return "Connected";
        return wifiEnabled ? "On" : "Off";
    }

    onWifiDeviceChanged: refreshAddress()
    onActiveChanged: refreshAddress()

    function enableWifi(enabled: bool): void { scanner.enableWifi(enabled); }
    function toggleWifi(): void { enableWifi(!wifiEnabled); }
    function rescan(): void { scanner.rescan(); }
    function getWifiStatus(): void { scanner.getWifiStatus(); }
    function updateConnections(): void { scanner.updateConnections(); }

    // Fresh state for the panel: what NetworkManager knows now, then a scan
    // if the last one is more than half a minute old.
    function refresh(): void {
        getWifiStatus();
        updateConnections();
        refreshAddress();
        if (wifiEnabled && Date.now() - lastScan > 30000)
            rescan();
    }

    function refreshAddress(): void {
        if (wifiDevice === "") {
            ipAddress = "";
            gateway = "";
            return;
        }
        scanner.refreshAddress(wifiDevice);
    }

    // Backslash-aware split for `nmcli -g` colon-separated output (nmcli
    // escapes literal colons and backslashes as \: and \\).
    function splitNmcli(line: string): var {
        const out = [];
        let cur = "";
        for (let i = 0; i < line.length; i++) {
            if (line[i] === "\\" && i + 1 < line.length) {
                cur += line[++i];
            } else if (line[i] === ":") {
                out.push(cur);
                cur = "";
            } else {
                cur += line[i];
            }
        }
        out.push(cur);
        return out;
    }

    // The strongest access point of `ssid` on each band it's on, in band
    // order: [{ band, signal, channel, bssid, active }].
    function reachOf(ssid: string): var {
        const best = {};
        for (const a of accessPoints) {
            if (a.ssid !== ssid)
                continue;
            const seen = best[a.band];
            if (!seen || (a.active && !seen.active) || (!seen.active && a.signal > seen.signal))
                best[a.band] = a;
        }
        return ["2.4", "5", "6"].filter(b => best[b]).map(b => ({
            band: b,
            signal: best[b].signal,
            channel: best[b].channel,
            bssid: best[b].bssid,
            active: best[b].active
        }));
    }

    function _execConnect(args, payload) {
        connectProc._stdinPayload = payload;
        connectProc.stdinEnabled = payload !== "";
        connectProc.exec(args);
    }

    function _connectWifiWithPassword(connection, password, ap) {
        if (connection.saved) {
            // Pass the password over stdin into a 0600 temp passwd-file
            // cleaned up on exit so it never appears in process argv.
            const args = [
                "bash", "-c",
                "set -euo pipefail; pf=$(mktemp \"${XDG_RUNTIME_DIR:-/tmp}/nmcli-pw.XXXXXX\"); trap 'rm -f -- \"$pf\"' EXIT; chmod 600 -- \"$pf\"; IFS= read -r pw; printf '802-11-wireless-security.psk:%s\\n' \"$pw\" > \"$pf\"; shift; nmcli connection up id \"$1\" ${2:+ap \"$2\"} passwd-file \"$pf\"",
                "bash", "unused", connection.name, ap ? ap.bssid : ""
            ];
            _execConnect(args, password + "\n");
            return;
        }
        // Use `nmcli --ask` and deliver the password on stdin so it stays off argv.
        const command = ["nmcli", "--ask", "dev", "wifi", "connect", connection.name];
        if (ap) {
            command.push("bssid", ap.bssid, "name", connection.name);
            root._unpin = connection.name;
        }
        _execConnect(command, password + "\n");
    }

    function _connectWifi(connection, password, band) {
        root.lastNetworkAttempt = connection.name;
        root.lastBandAttempt = band;
        root.lastErrorMessage = "";
        root.message = "";
        root._unpin = "";

        const ap = band !== "" ? reachOf(connection.name).find(r => r.band === band) : null;
        if (ap && connection.saved && (!password || password.length === 0)) {
            _execConnect(["nmcli", "connection", "up", "id", connection.name, "ap", ap.bssid], "");
            return;
        }
        if (password && password.length > 0) {
            _connectWifiWithPassword(connection, password, ap);
            return;
        }
        const command = ["nmcli", "dev", "wifi", "connect", connection.name];
        if (ap) {
            // a new profile made this way is tied to the access point;
            // it's let go once up, so it isn't held to one band for good
            command.push("bssid", ap.bssid, "name", connection.name);
            root._unpin = connection.name;
        }
        _execConnect(command, "");
    }

    // Joins a network: on `band` ("2.4" | "5" | "6") by way of its strongest
    // access point there, else ("") wherever NetworkManager likes.
    function connect(connection: Connection, password: string, band: string): void {
        if (connection.type === "wifi") {
            _connectWifi(connection, password, band);
        } else if (connection.type === "ethernet") {
            ethConnectProc.exec(["nmcli", "connection", "up", "uuid", connection.uuid]);
        }
    }

    function forget(name: string): void {
        forgetProc.exec(["nmcli", "connection", "delete", "id", name]);
    }

    // Takes down `connection`, else the active one.
    function disconnect(connection: var): void {
        const c = connection ?? active;
        if (!c) return;

        if (c.type === "wifi") {
            disconnectProc.exec(["nmcli", "connection", "down", "id", c.name]);
        } else {
            ethDisconnectProc.exec(["nmcli", "connection", "down", "uuid", c.uuid]);
        }
    }

    function bandOf(frequency: int): string {
        return frequency < 3000 ? "2.4" : frequency < 5925 ? "5" : "6";
    }

    function mergeConnections(newConns: var, connType: string): void {
        const rConns = root.connections;
        const same = (a, b) => connType === "wifi"
            ? (a.frequency === b.frequency && a.name === b.name && a.bssid === b.bssid)
            : a.uuid === b.uuid;
        const destroyed = rConns.filter(rc => rc.type === connType && !newConns.find(nc => same(nc, rc)));

        for (const conn of destroyed)
            rConns.splice(rConns.indexOf(conn), 1).forEach(c => c.destroy());

        for (const conn of newConns) {
            const match = rConns.find(c => same(c, conn));
            if (match) {
                match.lastIpcObject = conn;
            } else {
                rConns.push(connComp.createObject(root, { lastIpcObject: conn }));
            }
        }
    }

    NetworkScanner {
        id: scanner
        host: root
    }

    NetworkTraffic {
        id: traffic
        wifiDevice: root.wifiDevice
    }

    Process {
        id: connectProc
        property string _stdinPayload: ""
        stdinEnabled: false
        onStarted: {
            if (_stdinPayload !== "")
                write(_stdinPayload);
            _stdinPayload = "";
            stdinEnabled = false;
        }
        stdout: StdioCollector { }
        stderr: StdioCollector {
            onStreamFinished: {
                if (/secrets were required|incorrect|password|psk/i.test(text))
                    root.lastErrorMessage = "Incorrect password";
                else if (text.includes("Error"))
                    root.lastErrorMessage = "Couldn't connect";
            }
        }
        onExited: {
            if (exitCode === 0) {
                root.message = "ok";
                root.lastErrorMessage = "";
            } else {
                root.message = root.lastErrorMessage !== "" ? root.lastErrorMessage : "Connection failed";
            }
            // (also after a failure, in case the new profile was kept)
            if (root._unpin !== "")
                unpinProc.exec(["nmcli", "connection", "modify", "id", root._unpin, "802-11-wireless.bssid", ""]);
            root._unpin = "";
            updateConnections();
        }
    }

    // a profile made on one access point, let go of it (see connect())
    Process { id: unpinProc; stdinEnabled: false }
    Process { id: forgetProc; stdinEnabled: false; onExited: root.updateConnections() }
    Process { id: disconnectProc; stdinEnabled: false; onExited: root.updateConnections() }
    Process { id: ethConnectProc; stdinEnabled: false; onExited: root.updateConnections() }
    Process { id: ethDisconnectProc; stdinEnabled: false; onExited: root.updateConnections() }

    component Connection: QtObject {
        required property variant lastIpcObject
        readonly property string type: lastIpcObject.type
        readonly property string name: lastIpcObject.name
        readonly property string uuid: lastIpcObject.uuid
        readonly property string device: lastIpcObject.device
        readonly property bool active: lastIpcObject.active
        readonly property int strength: lastIpcObject.strength
        readonly property int frequency: lastIpcObject.frequency
        readonly property string bssid: lastIpcObject.bssid
        readonly property string security: lastIpcObject.security
        readonly property bool isSecure: security.length > 0
        readonly property bool saved: lastIpcObject.saved
        readonly property string band: lastIpcObject.band ?? ""
        readonly property list<string> bands: lastIpcObject.bands ?? []
        readonly property int channel: lastIpcObject.channel ?? 0
        readonly property int bandwidth: lastIpcObject.bandwidth ?? 0
        readonly property int rate: lastIpcObject.rate ?? 0
    }

    Component { id: connComp; Connection { } }
}
