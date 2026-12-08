pragma ComponentBehavior: Bound

import QtQuick

// Base of Theme: CPU, memory, GPU, thermal, and storage telemetry state + parsers.
Item {
    id: theme

    property int systemCpuPercent: 0
    readonly property int histLen: 60
    property list<int> cpuHist: []
    property list<int> memHist: []
    property list<int> gpuHist: []
    property list<int> tempHist: []
    property list<real> systemCpuHistory: []
    readonly property int systemCpuMaxSamples: 30
    property real _systemCpuPrevIdle: -1
    property real _systemCpuPrevTotal: -1
    property int systemCpuUserPercent: 0
    property int systemCpuSystemPercent: 0
    property int systemCpuIoWaitPercent: 0
    property real _systemCpuPrevUser: -1
    property real _systemCpuPrevSystem: -1
    property real _systemCpuPrevIoWait: -1
    property string cpuModelName: ""
    property int cpuCoreCount: 0
    property int cpuThreadCount: 0
    property int cpuClockMHz: 0
    property int cpuMaxClockMHz: 0
    property string cpuEnergyPreference: ""
    property string cpuScalingGovernor: ""
    property int cpuThrottleCount: 0
    property real systemLoad1: 0
    property real systemLoad5: 0
    property real systemLoad15: 0
    property string kernelRelease: ""
    property string cpuTopProcessesJson: "[]"

    property int systemMemTotalMiB: 0
    property int systemMemAvailMiB: 0
    property int systemMemFreeMiB: 0
    property int systemMemBuffersMiB: 0
    property int systemMemCachedMiB: 0
    property string memoryType: ""
    property int memorySpeedMTs: 0
    readonly property int systemMemUsedMiB: Math.max(0, systemMemTotalMiB - systemMemAvailMiB)
    readonly property int systemMemPercent: systemMemTotalMiB > 0
        ? Math.max(0, Math.min(100, Math.round(systemMemUsedMiB / systemMemTotalMiB * 100)))
        : 0
    readonly property real systemMemUsedGiB: systemMemUsedMiB / 1024
    readonly property real systemMemTotalGiB: systemMemTotalMiB / 1024

    property string gpuBackend: ""
    property string gpuName: ""
    property string gpuDriverVersion: ""
    property int gpuPercent: 0
    property int gpuBusyPercent: 0
    property int gpuMaxClockMHz: 0
    property int gpuTemperatureC: 0
    property int gpuMemoryUsedMiB: 0
    property int gpuMemoryTotalMiB: 0
    property int gpuClockMHz: 0
    property real gpuPowerW: 0
    property real gpuPowerLimitW: 0
    property string gpuPerformanceState: ""
    property int gpuFanPercent: 0
    readonly property bool gpuAvailable: gpuBackend !== ""

    property int cpuTemperatureC: 0
    property int cpuCoreMaxTemperatureC: 0
    property int cpuTemperatureMaxC: 0
    property int cpuTemperatureCriticalC: 0
    property int nvmeTemperatureC: 0
    property int nvmeTemperatureMaxC: 0
    property int nvmeTemperatureCriticalC: 0
    property int memoryTemperatureC: 0
    readonly property bool cpuTemperatureAvailable: cpuTemperatureC > 0

    property string barTemperatureSource: "cpu"
    readonly property int barTemperatureC: barTemperatureSource === "core" ? cpuCoreMaxTemperatureC
        : barTemperatureSource === "gpu" ? gpuTemperatureC
        : barTemperatureSource === "nvme" ? nvmeTemperatureC
        : barTemperatureSource === "memory" ? memoryTemperatureC
        : cpuTemperatureC
    readonly property bool barTemperatureAvailable: barTemperatureC > 0

    property int storagePercent: 0
    property real storageUsedBytes: 0
    property real storageTotalBytes: 0
    property bool storageAvailable: false
    readonly property real storageUsedGiB: storageUsedBytes / 1073741824
    readonly property real storageTotalGiB: storageTotalBytes / 1073741824
    property string storageDrivesJson: "[]"
    property bool storageInventoryAvailable: false

    function _pushIntHist(arr: list<int>, v: int): list<int> {
        const a = Array.from(arr)
        a.push(v)
        if (a.length > histLen) a.shift()
        return a
    }

    Connections {
        target: theme
        function onSystemCpuPercentChanged(): void { theme.cpuHist = theme._pushIntHist(theme.cpuHist, theme.systemCpuPercent) }
        function onSystemMemPercentChanged(): void { theme.memHist = theme._pushIntHist(theme.memHist, theme.systemMemPercent) }
        function onGpuPercentChanged(): void { theme.gpuHist = theme._pushIntHist(theme.gpuHist, theme.gpuPercent) }
        function onCpuTemperatureCChanged(): void { theme.tempHist = theme._pushIntHist(theme.tempHist, theme.cpuTemperatureC) }
    }

    function barTemperatureSourceValid(source: string): bool {
        return ["cpu", "core", "gpu", "nvme", "memory"].indexOf(source) >= 0
    }
    function barTemperatureSourceLabel(source: string): string {
        const labels = { core: "Hottest CPU core", gpu: "GPU", nvme: "NVMe", memory: "Memory" }
        return labels[source] || "CPU package"
    }
    function barTemperatureSourceAvailable(source: string): bool {
        if (source === "core") return cpuCoreMaxTemperatureC > 0
        if (source === "gpu") return gpuTemperatureC > 0
        if (source === "nvme") return nvmeTemperatureC > 0
        if (source === "memory") return memoryTemperatureC > 0
        return cpuTemperatureC > 0
    }

    function _cpuField(parts: list<string>, idx: int): real {
        const v = parseFloat(parts[idx])
        return isNaN(v) ? 0 : v
    }

    function _applyCpuDelta(total: real, idle: real, user: real, sys: real, iow: real): void {
        const dt = total - _systemCpuPrevTotal
        const busy = Math.round((dt - (idle - _systemCpuPrevIdle)) / dt * 100)
        systemCpuPercent = Math.max(0, Math.min(100, busy))
        systemCpuUserPercent = Math.max(0, Math.min(100, Math.round((user - _systemCpuPrevUser) / dt * 100)))
        systemCpuSystemPercent = Math.max(0, Math.min(100, Math.round((sys - _systemCpuPrevSystem) / dt * 100)))
        systemCpuIoWaitPercent = Math.max(0, Math.min(100, Math.round((iow - _systemCpuPrevIoWait) / dt * 100)))
        const h = Array.from(systemCpuHistory)
        h.push(systemCpuPercent / 100)
        if (h.length > systemCpuMaxSamples) h.shift()
        systemCpuHistory = h
    }

    function parseSystemCpu(text: string): void {
        const lines = String(text || "").split("\n")
        if (lines.length === 0 || lines[0].indexOf("cpu ") !== 0) return
        const parts = lines[0].trim().split(/\s+/)
        if (parts.length < 8) return
        const user = _cpuField(parts, 1) + _cpuField(parts, 2)
        const sys = _cpuField(parts, 3) + _cpuField(parts, 6) + _cpuField(parts, 7) + _cpuField(parts, 8)
        const iow = _cpuField(parts, 5)
        const idle = _cpuField(parts, 4) + iow
        let total = 0
        for (let i = 1; i < parts.length; i++) total += _cpuField(parts, i)
        if (total <= 0) return
        if (_systemCpuPrevTotal >= 0 && total > _systemCpuPrevTotal)
            _applyCpuDelta(total, idle, user, sys, iow)
        _systemCpuPrevIdle = idle; _systemCpuPrevTotal = total
        _systemCpuPrevUser = user; _systemCpuPrevSystem = sys; _systemCpuPrevIoWait = iow
    }

    function parseSystemMem(text: string): void {
        const vals = { "MemTotal:": 0, "MemAvailable:": 0, "MemFree:": 0, "Buffers:": 0, "Cached:": 0 }
        const lines = String(text || "").split("\n")
        for (let i = 0; i < lines.length; i++) {
            const p = lines[i].trim().split(/\s+/)
            if (p.length >= 2 && vals[p[0]] !== undefined) vals[p[0]] = parseInt(p[1]) || 0
        }
        if (vals["MemTotal:"] <= 0) return
        systemMemTotalMiB = Math.round(vals["MemTotal:"] / 1024)
        systemMemAvailMiB = Math.round(vals["MemAvailable:"] / 1024)
        systemMemFreeMiB = Math.round(vals["MemFree:"] / 1024)
        systemMemBuffersMiB = Math.round(vals["Buffers:"] / 1024)
        systemMemCachedMiB = Math.round(vals["Cached:"] / 1024)
    }

    function _parseCpuBlock(block: string, state: var): void {
        let physical = "0", core = "", proc = false
        const lines = block.split("\n")
        for (let j = 0; j < lines.length; j++) {
            const at = lines[j].indexOf(":")
            if (at < 0) continue
            const k = lines[j].slice(0, at).trim(), v = lines[j].slice(at + 1).trim()
            if (k === "processor") proc = true
            else if ((k === "model name" || k === "Hardware") && state.model === "") state.model = v
            else if (k === "physical id") physical = v
            else if (k === "core id") core = v
            else if (k === "cpu cores" && state.fallback === 0) state.fallback = parseInt(v) || 0
        }
        if (proc) state.threads++
        if (core !== "") state.cores[physical + ":" + core] = true
    }

    function parseCpuInfo(text: string): void {
        const state = { model: "", threads: 0, cores: {}, fallback: 0 }
        const blocks = String(text || "").trim().split(/\n\s*\n/)
        for (let i = 0; i < blocks.length; i++) _parseCpuBlock(blocks[i], state)
        cpuModelName = state.model.replace(/\(R\)|\(TM\)/g, "")
            .replace(/\s+CPU\s+@\s+.*$/, "").replace(/\s+/g, " ").trim()
        cpuThreadCount = state.threads
        const keys = Object.keys(state.cores)
        cpuCoreCount = keys.length > 0 ? keys.length : state.fallback
    }

    function parseSystemLoad(text: string): void {
        const f = String(text || "").trim().split(/\s+/)
        if (f.length < 3) return
        systemLoad1 = parseFloat(f[0]) || 0
        systemLoad5 = parseFloat(f[1]) || 0
        systemLoad15 = parseFloat(f[2]) || 0
    }

    function parseCpuDetail(text: string): void {
        const f = String(text || "").trim().split("|")
        if (f.length < 5) return
        cpuClockMHz = Math.max(0, parseInt(f[0]) || 0)
        cpuMaxClockMHz = Math.max(0, parseInt(f[1]) || 0)
        cpuEnergyPreference = String(f[2] || "").trim()
        cpuScalingGovernor = String(f[3] || "").trim()
        cpuThrottleCount = Math.max(0, parseInt(f[4]) || 0)
    }

    function parseCpuTopProcesses(text: string): void {
        const lines = String(text || "").split("\n")
        const out = []
        for (let i = 0; i < lines.length && out.length < 3; i++) {
            const m = lines[i].trim().match(/^(.*\S)\s+([0-9]+(?:[.,][0-9]+)?)$/)
            if (!m || m[1] === "ps") continue
            const pct = parseFloat(m[2].replace(",", "."))
            if (!isNaN(pct)) out.push({ name: m[1], percent: pct })
        }
        cpuTopProcessesJson = JSON.stringify(out)
    }

    function parseMemoryHardware(text: string): void {
        const matcher = /type:\s*(DDR[0-9]+)\b[^\n]*\bspeed:\s*([0-9]+)\s*MT\/s/gi
        let m, type = "", speed = 0
        while ((m = matcher.exec(String(text || ""))) !== null) {
            const cand = parseInt(m[2]) || 0
            if (type === "") type = m[1].toUpperCase()
            if (cand > 0 && (speed === 0 || cand < speed)) speed = cand
        }
        memoryType = type
        memorySpeedMTs = speed
    }

    function _resetGpu(): void {
        gpuBackend = ""; gpuName = ""; gpuDriverVersion = ""; gpuPercent = 0
        gpuBusyPercent = 0; gpuMaxClockMHz = 0; gpuTemperatureC = 0
        gpuMemoryUsedMiB = 0; gpuMemoryTotalMiB = 0; gpuClockMHz = 0
        gpuPowerW = 0; gpuPowerLimitW = 0; gpuPerformanceState = ""; gpuFanPercent = 0
    }

    function _num(v: string): real { const p = parseFloat(String(v || "").trim()); return isNaN(p) ? 0 : p }

    function parseGpuTelemetry(text: string): void {
        const f = String(text || "").trim().split("|")
        if (f.length < 12 || f[0] === "none") { _resetGpu(); return }
        gpuBackend = String(f[0] || "").trim()
        gpuName = String(f[1] || "").trim()
        gpuDriverVersion = String(f[2] || "").trim()
        gpuBusyPercent = Math.max(0, Math.min(100, Math.round(_num(f[3]))))
        gpuTemperatureC = Math.max(0, Math.round(_num(f[4])))
        gpuMemoryUsedMiB = Math.max(0, Math.round(_num(f[5])))
        gpuMemoryTotalMiB = Math.max(0, Math.round(_num(f[6])))
        gpuClockMHz = Math.max(0, Math.round(_num(f[7])))
        gpuPowerW = Math.max(0, _num(f[8]))
        gpuPowerLimitW = Math.max(0, _num(f[9]))
        gpuPerformanceState = String(f[10] || "").trim()
        gpuFanPercent = Math.max(0, Math.min(100, Math.round(_num(f[11]))))
        gpuMaxClockMHz = Math.max(0, Math.round(_num(f[12])))
        gpuPercent = gpuClockMHz > 0 && gpuMaxClockMHz > 0
            ? Math.max(0, Math.min(100, Math.round(_num(f[3]) * gpuClockMHz / gpuMaxClockMHz)))
            : gpuBusyPercent
    }

    function parseThermalTelemetry(text: string): void {
        const f = String(text || "").trim().split("|")
        const th = idx => { const v = parseInt(f[idx]); return isNaN(v) ? 0 : Math.max(0, Math.min(150, v)) }
        cpuTemperatureC = th(0); cpuCoreMaxTemperatureC = th(1)
        cpuTemperatureMaxC = th(2); cpuTemperatureCriticalC = th(3)
        nvmeTemperatureC = th(4); nvmeTemperatureMaxC = th(5)
        nvmeTemperatureCriticalC = th(6); memoryTemperatureC = th(7)
    }
}
