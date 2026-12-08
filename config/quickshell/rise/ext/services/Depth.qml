pragma Singleton
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import QtQuick

// Depth wallpapers (after Ryoku's Stage): the wallpaper's subject, cut out
// by dots-depth (rembg, scripts/dots-depth.py), drawn over the desktop clock
// and widgets by modules/depth/DepthLayer. Off until switched on:
// `qs -c rise ipc call depth toggle` or SUPER + CTRL + ALT + D. The switch is
// kept in ~/.local/state/dots/shell/depth.
//
// cuts[path] is the cut-out's file, "" while there's none (being made, no
// clear subject, a video). Cuts are made one at a time, at idle priority,
// and cached by dots-depth, so asking again is cheap.
Singleton {
    id: root

    property bool enabled: false
    property variant cuts: ({})
    // wallpapers dots-depth gave up on this session (no subject, video, error)
    property variant skipped: ({})
    property variant queue: []
    property string working: ""
    property bool _jobExited: false
    property bool _jobStreamDone: false
    property int _jobExitCode: -1
    property string _jobOut: ""

    readonly property string statePath: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/dots/shell/depth"

    function setEnabled(on) {
        enabled = !!on;
        skipped = ({});
        if (!enabled)
            queue = [];
        stateFile.setText(enabled ? "on\n" : "off\n");
    }

    function cutFor(path) {
        return path && cuts[path] ? cuts[path] : "";
    }

    // ask for path's cut-out; the layer binds to cuts[path]
    function request(path) {
        if (!enabled || !path || cuts[path] || skipped[path] || path === working || queue.indexOf(path) >= 0)
            return;
        queue = queue.concat([path]);
        next();
    }

    function next() {
        if (!enabled || working || queue.length === 0)
            return;
        working = queue[0];
        queue = queue.slice(1);
        _jobExited = false;
        _jobStreamDone = false;
        _jobExitCode = -1;
        _jobOut = "";
        // heavy (an ONNX model over the picture): lowest CPU and IO priority
        cutProc.exec(["systemd-run", "--user", "--quiet", "--wait", "--pipe", "--collect",
            "-p", "StandardInput=null", "-p", "Nice=19", "-p", "IOSchedulingClass=idle", "-p", "CPUWeight=idle",
            "dots-depth", working]);
    }

    function finishJob() {
        if (!_jobExited || !_jobStreamDone || !working)
            return;
        const p = working;
        const code = _jobExitCode;
        const out = _jobOut.trim();
        if (code === 0 && out.startsWith("/")) {
            const c = Object.assign({}, cuts);
            c[p] = out;
            cuts = c;
        } else if (code === 3 || code === 4) {
            // 3: no clear subject, 4: a video: don't ask again this session
            const s = Object.assign({}, skipped);
            s[p] = true;
            skipped = s;
        } else {
            // a failure (dots-depth missing, out of memory…): asked again
            // on the next wallpaper change or toggle
            console.warn("dots-depth failed (" + code + ") on " + p);
        }
        working = "";
        next();
    }

    Process {
        id: cutProc
        stdinEnabled: false
        stdout: StdioCollector {
            id: cutOut
            onStreamFinished: {
                root._jobOut = String(this.text || "");
                root._jobStreamDone = true;
                root.finishJob();
            }
        }
        onExited: code => {
            root._jobExitCode = code;
            root._jobExited = true;
            root.finishJob();
        }
    }

    FileView {
        id: stateFile
        path: root.statePath
        printErrors: false
        atomicWrites: true
        onLoaded: root.enabled = text().trim() === "on"
    }
}
