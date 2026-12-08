pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Io

// Part of Theme: storage inventory parser + telemetry FileViews, Processes, and Timers.
ThemeTelemetryBase {
    id: theme

    function _txt(v: var): string { return v === null || v === undefined ? "" : String(v).trim() }

    function _bestMount(mounts: var): string {
        let mountedAt = ""
        for (let m = 0; m < mounts.length; m++) {
            const c = _txt(mounts[m])
            if (c === "" || c === "[SWAP]") continue
            if (c === "/") return "/"
            if (mountedAt === "") mountedAt = c
        }
        return mountedAt
    }

    function _collectVolumes(node: var, target: var): void {
        const fs = _txt(node.fstype)
        const mountedAt = _bestMount(node.mountpoints || [])
        if (fs !== "") {
            const pct = parseInt(_txt(node["fsuse%"]).replace("%", ""))
            const fb = Number(_txt(node.fsavail)), ub = Number(_txt(node.fsused))
            target.push({
                fs: fs, mount: mountedAt,
                percent: isNaN(pct) ? -1 : Math.max(0, Math.min(100, pct)),
                freeBytes: _txt(node.fsavail) === "" || isNaN(fb) ? -1 : Math.max(0, fb),
                usedBytes: _txt(node.fsused) === "" || isNaN(ub) ? -1 : Math.max(0, ub)
            })
        }
        const kids = node.children || []
        for (let c = 0; c < kids.length; c++) _collectVolumes(kids[c], target)
    }

    function _summarizeDrive(device: var): var {
        const vols = []
        _collectVolumes(device, vols)
        const fss = []
        let mountedAt = "", usage = -1, freeB = -1, usedB = -1, bestTot = -1
        for (let v = 0; v < vols.length; v++) {
            const vol = vols[v]
            const lf = String(vol.fs).toLowerCase()
            if (vol.fs !== "" && ["crypto_luks", "lvm2_member", "linux_raid_member"].indexOf(lf) < 0 && fss.indexOf(vol.fs) < 0)
                fss.push(vol.fs)
            if (vol.mount === "") continue
            const tot = Math.max(0, vol.usedBytes) + Math.max(0, vol.freeBytes)
            if (mountedAt === "" || (vol.mount === "/" && mountedAt !== "/") || (mountedAt !== "/" && tot > bestTot)) {
                mountedAt = vol.mount; usage = vol.percent; freeB = vol.freeBytes; usedB = vol.usedBytes; bestTot = tot
            }
        }
        const name = _txt(device.name), tran = _txt(device.tran).toUpperCase()
        const rem = device.rm === true || device.hotplug === true || tran === "USB"
        const driveType = tran === "NVME" ? "nvme" : device.rota === true ? "hdd" : "ssd"
        const media = rem ? "USB DRIVE" : tran === "NVME" ? "NVME SSD"
            : (tran !== "" ? tran + " " : "") + (device.rota === true ? "HDD" : "SSD")
        return {
            name: name, model: _txt(device.model) || name, size: Number(device.size) || 0,
            driveType: driveType, media: media, fileSystems: fss.join(" + ").toUpperCase(),
            state: mountedAt !== "" ? mountedAt : (fss.length > 0 ? "Not mounted" : "No filesystem"),
            percent: usage, freeBytes: freeB, usedBytes: usedB,
            totalBytes: usedB >= 0 && freeB >= 0 ? usedB + freeB : -1
        }
    }

    function parseStorageInventory(text: string): void {
        let parsed
        try { parsed = JSON.parse(String(text || "")) }
        catch (e) { storageInventoryAvailable = false; storageDrivesJson = "[]"; return }
        const devices = parsed && parsed.blockdevices ? parsed.blockdevices : []
        const drives = []
        for (let i = 0; i < devices.length; i++) {
            const d = devices[i], name = _txt(d.name)
            if (d.type === "disk" && !/^(loop|ram|zram)/.test(name))
                drives.push(_summarizeDrive(d))
        }
        storageDrivesJson = JSON.stringify(drives)
        storageInventoryAvailable = true
    }

    function parseStorageTelemetry(text: string): void {
        const f = String(text || "").trim().split("|")
        if (f.length < 3) { storageAvailable = false; storagePercent = 0; storageUsedBytes = 0; storageTotalBytes = 0; return }
        const pct = parseInt(f[0]), used = parseFloat(f[1]), total = parseFloat(f[2])
        if (isNaN(pct) || isNaN(used) || isNaN(total) || total <= 0) { storageAvailable = false; return }
        storageAvailable = true
        storagePercent = Math.max(0, Math.min(100, pct))
        storageUsedBytes = Math.max(0, used)
        storageTotalBytes = Math.max(0, total)
    }

    FileView { id: systemCpuFile; path: "/proc/stat"; onLoaded: theme.parseSystemCpu(systemCpuFile.text()) }
    FileView { id: systemMemFile; path: "/proc/meminfo"; onLoaded: theme.parseSystemMem(systemMemFile.text()) }
    FileView { id: systemCpuInfoFile; path: "/proc/cpuinfo"; onLoaded: theme.parseCpuInfo(systemCpuInfoFile.text()) }
    FileView { id: systemLoadFile; path: "/proc/loadavg"; onLoaded: theme.parseSystemLoad(systemLoadFile.text()) }
    FileView { id: kernelReleaseFile; path: "/proc/sys/kernel/osrelease"; onLoaded: theme.kernelRelease = String(kernelReleaseFile.text() || "").trim() }

    Process {
        id: cpuDetailProc
        stdinEnabled: false
        command: ["bash", "-c",
            "sum=0; count=0; max=0; epp=''; governor=''; throttle=0; "
            + "for f in /sys/devices/system/cpu/cpu[0-9]*/cpufreq/scaling_cur_freq; do [[ -r $f ]] || continue; IFS= read -r v < \"$f\"; "
            + "[[ $v =~ ^[0-9]+$ ]] || continue; sum=$((sum + v)); count=$((count + 1)); done; "
            + "(( count > 0 )) && avg=$((sum / count / 1000)) || avg=0; "
            + "f=/sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_max_freq; [[ -r $f ]] && { IFS= read -r v < \"$f\"; [[ $v =~ ^[0-9]+$ ]] && max=$((v / 1000)); }; "
            + "f=/sys/devices/system/cpu/cpu0/cpufreq/energy_performance_preference; [[ -r $f ]] && IFS= read -r epp < \"$f\"; "
            + "f=/sys/devices/system/cpu/cpu0/cpufreq/scaling_governor; [[ -r $f ]] && IFS= read -r governor < \"$f\"; "
            + "f=/sys/devices/system/cpu/cpu0/thermal_throttle/package_throttle_count; [[ -r $f ]] && { IFS= read -r v < \"$f\"; [[ $v =~ ^[0-9]+$ ]] && throttle=$v; }; "
            + "printf '%s|%s|%s|%s|%s\\n' \"$avg\" \"$max\" \"$epp\" \"$governor\" \"$throttle\""]
        stdout: StdioCollector { onStreamFinished: theme.parseCpuDetail(this.text) }
    }

    Process {
        id: memoryHardwareProc
        stdinEnabled: false
        command: ["bash", "-c", "if command -v inxi >/dev/null 2>&1; then LC_ALL=C inxi -m -c 0 --no-host 2>/dev/null; fi"]
        running: true
        stdout: StdioCollector { onStreamFinished: theme.parseMemoryHardware(this.text) }
    }

    Process {
        id: cpuTopProcessesProc
        stdinEnabled: false
        command: ["ps", "-eo", "comm=,%cpu=", "--sort=-%cpu"]
        stdout: StdioCollector { onStreamFinished: theme.parseCpuTopProcesses(this.text) }
    }

    Process {
        id: gpuTelemetryProc
        stdinEnabled: false
        command: ["bash", "-c",
            "if command -v nvidia-smi >/dev/null 2>&1; then "
            + "IFS=, read -r name driver util temp used total clock power limit pstate fan maxclock < <(nvidia-smi --query-gpu=name,driver_version,utilization.gpu,temperature.gpu,memory.used,memory.total,clocks.current.graphics,power.draw,power.limit,pstate,fan.speed,clocks.max.graphics --format=csv,noheader,nounits 2>/dev/null | head -n1); "
            + "if [[ $util =~ ^[[:space:]]*[0-9]+[[:space:]]*$ && $temp =~ ^[[:space:]]*[0-9]+[[:space:]]*$ && $used =~ ^[[:space:]]*[0-9]+[[:space:]]*$ && $total =~ ^[[:space:]]*[0-9]+[[:space:]]*$ ]]; then "
            + "printf 'nvidia|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s\\n' \"$name\" \"$driver\" \"$util\" \"$temp\" \"$used\" \"$total\" \"$clock\" \"$power\" \"$limit\" \"$pstate\" \"$fan\" \"$maxclock\"; exit 0; fi; "
            + "fi; "
            + "for busy in /sys/class/drm/card*/device/gpu_busy_percent; do "
            + "[[ -r $busy ]] || continue; read -r util < \"$busy\"; temp=0; "
            + "for sensor in \"${busy%/gpu_busy_percent}\"/hwmon/hwmon*/temp1_input; do "
            + "[[ -r $sensor ]] || continue; read -r raw < \"$sensor\"; temp=$((raw / 1000)); break; done; "
            + "printf 'sysfs|GPU||%s|%s|0|0|0|0|0||0|0\\n' \"$util\" \"$temp\"; exit 0; done; "
            + "printf 'none||||||||||||\\n'"]
        stdout: StdioCollector {
            onStreamFinished: {
                theme.parseGpuTelemetry(this.text)
                if (this.text.indexOf("nvidia|") === 0) theme._gpuStream = true
            }
        }
    }

    property bool _gpuStream: false
    readonly property bool _gpuWanted: theme.modGpu || theme.isPanelOpen("gpu") || theme.isPanelOpen("thermals") || theme.isPanelOpen("dashboard") || theme.isPanelOpen("gameBar")
    Process {
        id: gpuStreamProc
        stdinEnabled: false
        command: ["nvidia-smi", "-i", "0",
            "--query-gpu=name,driver_version,utilization.gpu,temperature.gpu,memory.used,memory.total,clocks.current.graphics,power.draw,power.limit,pstate,fan.speed,clocks.max.graphics",
            "--format=csv,noheader,nounits", "-lms", "2500"]
        running: theme._gpuWanted && theme._gpuStream
        stdout: SplitParser { onRead: line => theme.parseGpuTelemetry("nvidia|" + line.split(",").map(f => f.trim()).join("|")) }
        onExited: if (theme._gpuWanted) theme._gpuStream = false
    }

    Process {
        id: cpuTemperatureProc
        stdinEnabled: false
        command: ["bash", "-c",
            "cpu=0; core=0; cpu_max=0; cpu_crit=0; nvme=0; nvme_max=0; nvme_crit=0; dimm=0; "
            + "for d in /sys/class/hwmon/hwmon*; do [[ -r $d/name ]] || continue; IFS= read -r name < \"$d/name\"; "
            + "case $name in coretemp|k10temp|zenpower|cpu_thermal) "
            + "for input in \"$d\"/temp*_input; do [[ -r $input ]] || continue; raw=0; IFS= read -r raw < \"$input\"; [[ $raw =~ ^[0-9]+$ ]] || continue; "
            + "label_file=${input%_input}_label; label=''; [[ -r $label_file ]] && IFS= read -r label < \"$label_file\"; value=$((raw / 1000)); "
            + "case $label in 'Package id 0'|Tctl|Tdie|'CPU Package'|CPU) cpu=$value; max_file=${input%_input}_max; crit_file=${input%_input}_crit; "
            + "[[ -r $max_file ]] && { IFS= read -r v < \"$max_file\"; [[ $v =~ ^[0-9]+$ ]] && cpu_max=$((v / 1000)); }; "
            + "[[ -r $crit_file ]] && { IFS= read -r v < \"$crit_file\"; [[ $v =~ ^[0-9]+$ ]] && cpu_crit=$((v / 1000)); };; "
            + "Core*) (( value > core )) && core=$value;; esac; (( cpu == 0 )) && cpu=$value; done;; "
            + "nvme) for label_file in \"$d\"/temp*_label; do [[ -r $label_file ]] || continue; IFS= read -r label < \"$label_file\"; [[ $label == Composite ]] || continue; "
            + "input=${label_file%_label}_input; [[ -r $input ]] || continue; IFS= read -r raw < \"$input\"; [[ $raw =~ ^[0-9]+$ ]] || continue; nvme=$((raw / 1000)); "
            + "max_file=${input%_input}_max; crit_file=${input%_input}_crit; [[ -r $max_file ]] && { IFS= read -r v < \"$max_file\"; [[ $v =~ ^[0-9]+$ ]] && nvme_max=$((v / 1000)); }; "
            + "[[ -r $crit_file ]] && { IFS= read -r v < \"$crit_file\"; [[ $v =~ ^[0-9]+$ ]] && nvme_crit=$((v / 1000)); }; break; done;; "
            + "jc42) for input in \"$d\"/temp*_input; do [[ -r $input ]] || continue; IFS= read -r raw < \"$input\"; [[ $raw =~ ^[0-9]+$ ]] || continue; "
            + "value=$((raw / 1000)); (( value > dimm )) && dimm=$value; done;; esac; done; "
            + "if (( cpu == 0 )); then for zone in /sys/class/thermal/thermal_zone*; do [[ -r $zone/type && -r $zone/temp ]] || continue; "
            + "IFS= read -r type < \"$zone/type\"; case $type in x86_pkg_temp|cpu-thermal|cpu_thermal) IFS= read -r raw < \"$zone/temp\"; "
            + "[[ $raw =~ ^[0-9]+$ ]] && { cpu=$((raw / 1000)); break; };; esac; done; fi; "
            + "printf '%s|%s|%s|%s|%s|%s|%s|%s\\n' \"$cpu\" \"$core\" \"$cpu_max\" \"$cpu_crit\" \"$nvme\" \"$nvme_max\" \"$nvme_crit\" \"$dimm\""]
        stdout: StdioCollector { onStreamFinished: theme.parseThermalTelemetry(this.text) }
    }

    Process {
        id: storageTelemetryProc
        stdinEnabled: false
        command: ["bash", "-c", "LC_ALL=C df -P -B1 / 2>/dev/null | awk 'NR == 2 { gsub(/%/, \"\", $5); printf \"%s|%s|%s\\n\", $5, $3, $2 }'"]
        stdout: StdioCollector { onStreamFinished: theme.parseStorageTelemetry(this.text) }
    }

    Process {
        id: storageInventoryProc
        stdinEnabled: false
        command: ["lsblk", "-J", "-b", "-o", "NAME,PATH,TYPE,SIZE,FSTYPE,FSUSED,FSAVAIL,FSUSE%,MOUNTPOINTS,MODEL,TRAN,ROTA,RM,HOTPLUG"]
        stdout: StdioCollector { onStreamFinished: theme.parseStorageInventory(this.text) }
    }

    Timer {
        interval: (theme.modCpu || theme.isPanelOpen("cpu") || theme.modMemory || theme.isPanelOpen("memory") || theme.isPanelOpen("dashboard") || theme.isPanelOpen("gameBar")) ? 2000 : 10000
        running: true; repeat: true; triggeredOnStart: true
        onTriggered: { systemCpuFile.reload(); systemLoadFile.reload(); systemMemFile.reload() }
    }
    Timer { interval: 2500; running: theme.isPanelOpen("cpu"); repeat: true; triggeredOnStart: true; onTriggered: if (!cpuDetailProc.running) cpuDetailProc.running = true }
    Timer { interval: 3000; running: theme.isPanelOpen("cpu"); repeat: true; triggeredOnStart: true; onTriggered: if (!cpuTopProcessesProc.running) cpuTopProcessesProc.running = true }
    Timer { interval: 2500; running: theme._gpuWanted && !theme._gpuStream; repeat: true; triggeredOnStart: true; onTriggered: if (!gpuTelemetryProc.running) gpuTelemetryProc.running = true }
    Timer { interval: 5000; running: theme.modCpuTemperature || theme.isPanelOpen("cpu") || theme.isPanelOpen("thermals") || theme.isPanelOpen("dashboard") || theme.isPanelOpen("gameBar"); repeat: true; triggeredOnStart: true; onTriggered: if (!cpuTemperatureProc.running) cpuTemperatureProc.running = true }
    Timer { interval: 30000; running: theme.modStorage || theme.isPanelOpen("storage") || theme.isPanelOpen("dashboard"); repeat: true; triggeredOnStart: true; onTriggered: if (!storageTelemetryProc.running) storageTelemetryProc.running = true }
    Timer { interval: theme.isPanelOpen("storage") ? 5000 : 60000; running: theme.modStorage || theme.isPanelOpen("storage") || theme.isPanelOpen("dashboard"); repeat: true; triggeredOnStart: true; onTriggered: if (!storageInventoryProc.running) storageInventoryProc.running = true }
}
