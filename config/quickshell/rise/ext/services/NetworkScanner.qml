pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io

// nmcli polling and parsing helper for Network.qml.
QtObject {
    id: scannerRoot

    required property QtObject host

    readonly property bool scanning: rescanProc.running

    function enableWifi(enabled: bool): void {
        enableWifiProc.exec(["nmcli", "radio", "wifi", enabled ? "on" : "off"]);
    }

    function rescan(): void {
        rescanProc.running = true;
    }

    function getWifiStatus(): void {
        wifiStatusProc.running = true;
    }

    function updateConnections(): void {
        getSavedNetworks.running = true;
    }

    function refreshAddress(dev: string): void {
        addressProc.exec(["nmcli", "-g", "IP4.ADDRESS,IP4.GATEWAY", "device", "show", "--", dev]);
    }

    function _parseWifiLine(line) {
        const net = host.splitNmcli(line);
        const name = net[3] || "";
        const frequency = parseInt(net[2]) || 0;
        return {
            type: "wifi",
            active: net[0] === "yes",
            strength: parseInt(net[1]) || 0,
            frequency: frequency,
            band: host.bandOf(frequency),
            name: name,
            bssid: net[4] || "",
            security: net[5] || "",
            channel: parseInt(net[6]) || 0,
            bandwidth: parseInt(net[7]) || 20,
            rate: parseInt(net[8]) || 0,
            device: net[9] || "",
            saved: name !== "" && host.savedNetworks.includes(name),
            uuid: ""
        };
    }

    function _toAccessPoint(n) {
        return {
            ssid: n.name,
            bssid: n.bssid,
            signal: n.strength,
            frequency: n.frequency,
            band: n.band,
            channel: n.channel,
            bandwidth: n.bandwidth,
            rate: n.rate,
            security: n.security,
            device: n.device,
            active: n.active,
            saved: n.saved
        };
    }

    function _preferWifi(existing, candidate) {
        if (!existing) return true;
        if (candidate.active && !existing.active) return true;
        return !candidate.active && !existing.active && candidate.strength > existing.strength;
    }

    function _handleWifiList(raw) {
        const heard = raw.trim().split("\n").filter(n => n.length > 0).map(n => _parseWifiLine(n));
        host.accessPoints = heard.map(n => _toAccessPoint(n));

        // One entry per SSID: the access point in use, else the strongest;
        // it also lists every band the SSID is on.
        const networkMap = new Map();
        const bands = new Map();
        for (const network of heard.filter(n => n.name.length > 0)) {
            bands.set(network.name, (bands.get(network.name) ?? []).concat([network.band]));
            if (_preferWifi(networkMap.get(network.name), network))
                networkMap.set(network.name, network);
        }
        for (const [name, network] of networkMap)
            network.bands = ["2.4", "5", "6"].filter(b => bands.get(name).includes(b));

        host.mergeConnections(Array.from(networkMap.values()), "wifi");
    }

    readonly property Process _wifiStatusProc: Process {
        id: wifiStatusProc
        running: true
        stdinEnabled: false
        command: ["nmcli", "radio", "wifi"]
        environment: ({ LANG: "C.UTF-8", LC_ALL: "C.UTF-8" })
        stdout: StdioCollector {
            onStreamFinished: {
                scannerRoot.host.wifiEnabled = text.trim() === "enabled";
                if (!scannerRoot.host.wifiEnabled) {
                    scannerRoot.host.lastErrorMessage = "";
                    scannerRoot.host.message = "";
                    scannerRoot.host.lastNetworkAttempt = "";
                }
            }
        }
    }

    readonly property Process _enableWifiProc: Process {
        id: enableWifiProc
        stdinEnabled: false
        onExited: {
            scannerRoot.getWifiStatus();
            scannerRoot.updateConnections();
        }
    }

    readonly property Process _rescanProc: Process {
        id: rescanProc
        stdinEnabled: false
        command: ["nmcli", "dev", "wifi", "list", "--rescan", "yes"]
        onExited: {
            scannerRoot.host.lastScan = Date.now();
            scannerRoot.updateConnections();
        }
    }

    readonly property Process _addressProc: Process {
        id: addressProc
        stdinEnabled: false
        environment: ({ LANG: "C.UTF-8", LC_ALL: "C.UTF-8" })
        stdout: StdioCollector {
            onStreamFinished: {
                // "10.0.0.5/24" (several are joined by " | "), then the gateway
                const lines = text.trim().split("\n");
                scannerRoot.host.ipAddress = (lines[0] ?? "").split(" | ")[0].split("/")[0];
                scannerRoot.host.gateway = (lines[1] ?? "").trim();
            }
        }
    }

    readonly property Process _getSavedNetworks: Process {
        id: getSavedNetworks
        running: true
        stdinEnabled: false
        command: ["nmcli", "-g", "NAME,TYPE", "connection", "show"]
        environment: ({ LANG: "C.UTF-8", LC_ALL: "C.UTF-8" })
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n").filter(l => l.length > 0);
                scannerRoot.host.savedNetworks = lines
                    .map(line => scannerRoot.host.splitNmcli(line))
                    .filter(parts => parts[1] === "802-11-wireless")
                    .map(parts => parts[0]);
            }
        }
        onExited: {
            getWifiNetworks.running = true;
            getEthConnections.running = true;
        }
    }

    // NetworkManager's list as it stands; scans are rescan()'s business.
    readonly property Process _getWifiNetworks: Process {
        id: getWifiNetworks
        running: true
        stdinEnabled: false
        command: ["nmcli", "-g", "ACTIVE,SIGNAL,FREQ,SSID,BSSID,SECURITY,CHAN,BANDWIDTH,RATE,DEVICE", "d", "w", "list", "--rescan", "no"]
        environment: ({ LANG: "C.UTF-8", LC_ALL: "C.UTF-8" })
        stdout: StdioCollector {
            onStreamFinished: scannerRoot._handleWifiList(text)
        }
    }

    readonly property Process _getEthConnections: Process {
        id: getEthConnections
        running: true
        stdinEnabled: false
        command: ["nmcli", "-g", "NAME,UUID,TYPE,DEVICE,STATE", "connection", "show"]
        environment: ({ LANG: "C.UTF-8", LC_ALL: "C.UTF-8" })
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n").filter(l => l.length > 0);
                const ethConns = lines
                    .map(line => scannerRoot.host.splitNmcli(line))
                    .filter(parts => parts[2] === "802-3-ethernet" || parts[2] === "gsm" || parts[2] === "bluetooth")
                    .map(parts => ({
                        type: "ethernet",
                        name: parts[0],
                        uuid: parts[1],
                        device: parts[3],
                        active: parts[4] === "activated",
                        strength: 100,
                        frequency: 0,
                        bssid: "",
                        security: "",
                        saved: true
                    }));

                scannerRoot.host.mergeConnections(ethConns, "ethernet");
            }
        }
    }
}
