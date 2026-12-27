import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "RestoreModel.js" as RestoreModel

Panel {
    id: root
    moduleName: "gdrive-backup"
    ipcTarget: "gdrive-backup"
    manageIpc: false

    readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
    readonly property color mutedForeground: Qt.darker(foreground, 1.5)
    readonly property color surfaceBackground: Commons.Color.background
    readonly property color surfaceBorder: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.18)
    readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
    readonly property color okColor: "#a6e3a1"
    readonly property color warnColor: "#f9e2af"
    readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

    readonly property bool isVertical: root.vertical || (root.bar ? Boolean(root.bar.vertical) : false)
    readonly property string barPosition: root.bar ? String(root.bar.position || "top") : "top"
    readonly property int resolvedBarSize: {
        if (root.bar && root.bar.barSize > 0) return root.bar.barSize;
        if (root.barSize > 0) return root.barSize;
        return 0;
    }

    readonly property int refreshIntervalSec: Math.max(5, Number(setting("refreshIntervalSec", 60)))
    readonly property string terminalCmd: String(setting("terminal", "xdg-terminal-exec"))
    readonly property string defaultRestoreDir: String(setting("defaultRestoreDir", "~/Restored"))
    readonly property string backupCmd: "omarchy-gdrive-backup"
    readonly property real iconPixelSize: (Style.bar && Style.bar.iconSize > 0) ? Style.bar.iconSize : 14

    // Panel view & restore browser state (kept on root so background restores persist)
    property string panelView: "overview" // "overview" | "restore"
    property string restoreStep: "snapshots" // "snapshots" | "browse" | "confirm" | "running" | "done"
    property string restoreBackStep: "browse"

    property var snapshotsList: []
    property bool snapshotsLoading: false
    property string snapshotsError: ""

    property var selectedSnapshot: null

    property string currentBrowseDir: "/"
    property var browseEntries: []
    property int browseTotalCount: 0
    property bool browseTruncated: false
    property bool browseLoading: false
    property string browseError: ""
    property bool searchActive: false
    property string searchQuery: ""
    property var browseCache: ({})
    property int browseReqSeq: 0
    property int activeBrowseReqSeq: 0
    property string activeBrowseKind: "" // "ls" | "find"
    property string activeBrowseCacheKey: ""

    property var selectedPathsMap: ({})

    property string restoreDestMode: "safe" // "safe" | "original"
    property string restoreTargetPath: ""
    property string restoreOverwrite: "never" // "never" | "if-newer" | "always"

    property bool dryRunRunning: false
    property var dryRunResult: null
    property string dryRunError: ""

    property bool restoreRunning: false
    property bool restoreCancelled: false
    property bool restoreCancelling: false
    property real restorePercent: 0
    property int restoreFilesDone: 0
    property int restoreFilesTotal: 0
    property real restoreBytesDone: 0
    property real restoreBytesTotal: 0
    property var restoreResult: null
    property bool restoreGotResultLine: false

    property var statusData: ({
        state: "unconfigured",
        configured: false,
        hasRestic: false,
        hasRclone: false,
        hasRemote: false,
        hasPassword: false,
        repository: "",
        backupRoot: "",
        stale: false,
        hoursSinceSuccess: null,
        lastRun: null,
        lastSuccess: null,
        lastDurationSec: null,
        lastError: null,
        snapshotId: null,
        filesNew: null,
        filesChanged: null,
        bytesAdded: null,
        dryRun: false,
        schedule: "daily",
        scheduleTime: "03:00",
        scheduleWeekday: "Sun",
        timerEnabled: false,
        nextRun: null
    })

    function scheduleLabel() {
        var s = statusData.schedule || "daily";
        var t = statusData.scheduleTime || "03:00";
        var d = statusData.scheduleWeekday || "Sun";
        if (s === "manual") return "Off";
        if (s === "hourly") return "Hourly";
        if (s === "every-6h") return "Every 6h";
        if (s === "daily") return "Daily · " + t;
        if (s === "weekly") return "Weekly · " + d + " " + t;
        return s;
    }

    function applySchedule(preset, timeStr, weekday) {
        var s = preset || statusData.schedule || "daily";
        var t = timeStr || statusData.scheduleTime || "03:00";
        var d = weekday || statusData.scheduleWeekday || "Sun";
        root.runInBackground(["schedule", s, t, d]);
    }

    function shiftScheduleHour(delta) {
        var cur = String(statusData.scheduleTime || "03:00");
        var parts = cur.split(":");
        var hh = parseInt(parts[0], 10);
        var mm = parts.length > 1 ? parseInt(parts[1], 10) : 0;
        if (isNaN(hh)) hh = 3;
        if (isNaN(mm)) mm = 0;
        hh = (hh + delta + 24) % 24;
        var hhStr = (hh < 10 ? "0" : "") + hh;
        var mmStr = (mm < 10 ? "0" : "") + mm;
        applySchedule(statusData.schedule, hhStr + ":" + mmStr, statusData.scheduleWeekday);
    }

    function formatAge(hours) {
        if (hours === null || hours === undefined) return "—";
        if (hours < 1) return Math.max(1, Math.round(hours * 60)) + "m";
        if (hours < 48) return Math.round(hours) + "h";
        return Math.round(hours / 24) + "d";
    }

    function formatBytes(bytes) {
        if (bytes === null || bytes === undefined) return "—";
        if (bytes < 1024) return bytes + " B";
        if (bytes < 1048576) return (bytes / 1024).toFixed(1) + " KB";
        if (bytes < 1073741824) return (bytes / 1048576).toFixed(1) + " MB";
        return (bytes / 1073741824).toFixed(2) + " GB";
    }

    function indicatorColor() {
        var s = statusData.state;
        if (root.restoreRunning) return foreground;
        if (s === "running") return foreground;
        if (s === "error") return urgent;
        if (!statusData.configured) return warnColor;
        if (statusData.stale) return warnColor;
        if (s === "ok" || (s === "idle" && !!statusData.lastSuccess)) return okColor;
        return mutedForeground;
    }

    function statusHeadline() {
        if (root.restoreCancelling) return "Cancelling restore…";
        if (root.restoreRunning) return "Restoring… (" + Math.round(root.restorePercent * 100) + "%)";
        var s = statusData.state;
        if (s === "running") return "Backup running…";
        if (s === "error") return "Last backup failed";
        if (!statusData.configured) return "Setup required";
        if (statusData.stale) return "Backup is stale";
        if (s === "ok" || (s === "idle" && !!statusData.lastSuccess)) return "Backed up";
        return "Ready";
    }

    function openRestoreView() {
        root.panelView = "restore";
        if (root.restoreRunning) {
            root.restoreStep = "running";
            return;
        }
        root.restoreStep = "snapshots";
        if (root.snapshotsList.length === 0 && !root.snapshotsLoading) {
            root.loadSnapshots();
        }
    }

    function loadSnapshots() {
        root.snapshotsLoading = true;
        root.snapshotsError = "";
        root.browseCache = ({});
        snapshotsProc.running = false;
        snapshotsProc.running = true;
    }

    function snapshotRootFor(snap) {
        if (snap && snap.paths && snap.paths.length > 0) {
            return RestoreModel.normalizePath(snap.paths[0]);
        }
        if (root.statusData && root.statusData.backupRoot) {
            return RestoreModel.normalizePath(root.statusData.backupRoot);
        }
        return "/";
    }

    function selectSnapshotForRestore(snap, fullRestoreDirectly) {
        root.selectedSnapshot = snap;
        root.selectedPathsMap = ({});
        root.searchActive = false;
        root.searchQuery = "";
        root.browseEntries = [];
        root.browseTotalCount = 0;
        root.browseTruncated = false;
        root.browseError = "";
        root.dryRunResult = null;
        root.dryRunError = "";
        root.restoreDestMode = "safe";
        root.restoreOverwrite = "never";
        root.restoreTargetPath = RestoreModel.defaultTargetDir(root.defaultRestoreDir, snap ? snap.shortId : "snapshot");
        var rootDir = root.snapshotRootFor(snap);
        root.currentBrowseDir = rootDir;
        if (fullRestoreDirectly) {
            root.restoreBackStep = "snapshots";
            root.restoreStep = "confirm";
        } else {
            root.restoreBackStep = "browse";
            root.restoreStep = "browse";
            root.navigateSnapshotDir(rootDir);
        }
    }

    function navigateSnapshotDir(dir) {
        if (!root.selectedSnapshot) return;
        var snapId = String(root.selectedSnapshot.shortId || root.selectedSnapshot.id || "");
        if (!RestoreModel.isValidSnapshotId(snapId)) {
            root.browseError = "Invalid snapshot ID.";
            return;
        }
        var normDir = RestoreModel.normalizePath(dir);
        root.currentBrowseDir = normDir;
        root.searchActive = false;
        root.searchQuery = "";
        root.browseError = "";

        var cacheKey = snapId + "::" + normDir;
        if (root.browseCache[cacheKey]) {
            var cached = root.browseCache[cacheKey];
            root.browseEntries = cached.entries || [];
            root.browseTotalCount = Number(cached.totalCount || 0);
            root.browseTruncated = Boolean(cached.truncated);
            root.browseLoading = false;
            return;
        }

        root.browseReqSeq += 1;
        root.activeBrowseReqSeq = root.browseReqSeq;
        root.activeBrowseKind = "ls";
        root.activeBrowseCacheKey = cacheKey;
        root.browseLoading = true;
        root.browseEntries = [];
        root.browseTotalCount = 0;
        root.browseTruncated = false;

        browseProc.running = false;
        browseProc.command = [root.backupCmd, "ls", snapId, normDir, "--json"];
        browseProc.running = true;
    }

    function runSnapshotSearch(query) {
        if (!root.selectedSnapshot) return;
        var q = String(query || "").trim();
        if (!q) return;
        var snapId = String(root.selectedSnapshot.shortId || root.selectedSnapshot.id || "");
        if (!RestoreModel.isValidSnapshotId(snapId)) return;

        root.browseReqSeq += 1;
        root.activeBrowseReqSeq = root.browseReqSeq;
        root.activeBrowseKind = "find";
        root.activeBrowseCacheKey = "";
        root.searchActive = true;
        root.searchQuery = q;
        root.browseLoading = true;
        root.browseError = "";
        root.browseEntries = [];
        root.browseTotalCount = 0;
        root.browseTruncated = false;

        browseProc.running = false;
        browseProc.command = [root.backupCmd, "find", snapId, q, "--dir", root.currentBrowseDir, "--json"];
        browseProc.running = true;
    }

    function buildRestoreArgs(isDryRun) {
        var snap = root.selectedSnapshot;
        var snapId = snap ? String(snap.shortId || snap.id || "") : "";
        var rootPath = (snap && snap.paths && snap.paths.length === 1) ? String(snap.paths[0]) : "";
        var target = root.restoreDestMode === "original"
            ? (rootPath || String(root.statusData.backupRoot || "/"))
            : String(root.restoreTargetPath || "").trim();
        var overwrite = root.restoreDestMode === "original" ? root.restoreOverwrite : "always";

        var args = ["restore", snapId, "--target", target, "--overwrite", overwrite, "--json"];
        if (isDryRun) args.push("--dry-run");
        if (rootPath && RestoreModel.canStripRoot(root.selectedPathsMap, rootPath)) {
            args.push("--root", rootPath);
        }
        var sum = RestoreModel.selectionSummary(root.selectedPathsMap);
        for (var i = 0; i < sum.items.length; i++) {
            args.push("--include", sum.items[i].path);
        }
        return args;
    }

    function startDryRun() {
        if (!root.selectedSnapshot || root.dryRunRunning || root.restoreRunning) return;
        root.dryRunRunning = true;
        root.dryRunResult = null;
        root.dryRunError = "";
        dryRunProc.running = false;
        dryRunProc.command = [root.backupCmd].concat(root.buildRestoreArgs(true));
        dryRunProc.running = true;
    }

    function startRestoreJob() {
        if (!root.selectedSnapshot || root.restoreRunning) return;
        root.restoreRunning = true;
        root.restoreCancelled = false;
        root.restoreCancelling = false;
        root.restoreGotResultLine = false;
        restoreCancelFallback.stop();
        root.restorePercent = 0;
        root.restoreFilesDone = 0;
        root.restoreFilesTotal = 0;
        root.restoreBytesDone = 0;
        root.restoreBytesTotal = 0;
        root.restoreResult = null;
        root.restoreStep = "running";

        restoreProc.running = false;
        restoreProc.command = [root.backupCmd].concat(root.buildRestoreArgs(false));
        restoreProc.running = true;
    }

    function cancelRestoreJob() {
        if (!root.restoreRunning || root.restoreCancelling) return;
        root.restoreCancelled = true;
        root.restoreCancelling = true;
        restoreProc.signal(15);
        restoreCancelFallback.restart();
    }

    function handleRestoreJsonLine(line) {
        var txt = String(line || "").trim();
        if (!txt) return;
        var obj = null;
        try {
            obj = JSON.parse(txt);
        } catch (e) {
            return;
        }
        if (!obj || typeof obj !== "object") return;
        var mt = obj.message_type || "";
        if (mt === "status") {
            if (obj.percent_done !== undefined && obj.percent_done !== null) {
                root.restorePercent = Number(obj.percent_done);
            }
            if (obj.files_restored !== undefined) root.restoreFilesDone = Number(obj.files_restored || 0);
            if (obj.total_files !== undefined) root.restoreFilesTotal = Number(obj.total_files || 0);
            if (obj.bytes_restored !== undefined) root.restoreBytesDone = Number(obj.bytes_restored || 0);
            if (obj.total_bytes !== undefined) root.restoreBytesTotal = Number(obj.total_bytes || 0);
        } else if (mt === "summary") {
            if (obj.files_restored !== undefined) root.restoreFilesDone = Number(obj.files_restored || 0);
            if (obj.total_files !== undefined) root.restoreFilesTotal = Number(obj.total_files || 0);
            if (obj.bytes_restored !== undefined) root.restoreBytesDone = Number(obj.bytes_restored || 0);
            if (obj.total_bytes !== undefined) root.restoreBytesTotal = Number(obj.total_bytes || 0);
            root.restorePercent = 1.0;
        } else if (mt === "result") {
            root.restoreGotResultLine = true;
            root.restoreResult = obj;
            if (obj.ok) {
                root.restorePercent = 1.0;
                if (obj.filesRestored !== undefined) root.restoreFilesDone = Number(obj.filesRestored || 0);
                if (obj.bytesRestored !== undefined) root.restoreBytesDone = Number(obj.bytesRestored || 0);
            }
        }
    }

    function openTargetFolder(path) {
        var p = String(path || "").trim();
        if (!p) return;
        var home = String(Quickshell.env("HOME") || "");
        if (home) {
            if (p === "~") p = home;
            else if (p.indexOf("~/") === 0) p = home + p.slice(1);
        }
        if (p.charAt(0) !== "/") return;
        Quickshell.execDetached(["xdg-open", p]);
    }

    function runInBackground(args) {
        actionProc.command = [backupCmd].concat(args);
        actionProc.running = false;
        actionProc.running = true;
        refreshSoonTimer.restart();
    }

    function runInTerminal(subcmd) {
        if (subcmd !== "log" && subcmd !== "setup") return;
        root.close();
        Quickshell.execDetached([
            terminalCmd, "bash", "-lc",
            '"$1" "$2"; echo; read -r -p "Press Enter to close..." _',
            "_", backupCmd, subcmd
        ]);
    }

    function refreshStatus() {
        if (!statusProc.running) {
            statusProc.running = true;
        }
    }

    function togglePanel() {
        if (root.opened) root.close();
        else {
            root.refreshStatus();
            root.open();
        }
    }

    onOpenedChanged: {
        if (opened) {
            refreshStatus();
            Qt.callLater(function() { keyCatcher.forceActiveFocus(); });
        }
    }

    implicitWidth: root.isVertical
        ? (root.resolvedBarSize > 0 ? root.resolvedBarSize : button.implicitWidth)
        : button.implicitWidth
    implicitHeight: root.isVertical
        ? button.implicitHeight
        : (root.resolvedBarSize > 0 ? root.resolvedBarSize : button.implicitHeight)

    Process {
        id: statusProc
        command: [root.backupCmd, "status", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                var txt = (text || "").trim();
                if (!txt) return;
                try {
                    root.statusData = JSON.parse(txt);
                } catch (e) {
                    // keep previous status
                }
            }
        }
    }

    Process {
        id: actionProc
        onExited: root.refreshStatus()
    }

    Process {
        id: snapshotsProc
        command: [root.backupCmd, "snapshots", "--json", "--latest", "20"]
        property string errBuf: ""
        stdout: StdioCollector {
            onStreamFinished: {
                var txt = (text || "").trim();
                if (!txt) {
                    root.snapshotsList = [];
                    return;
                }
                try {
                    var parsed = JSON.parse(txt);
                    root.snapshotsList = Array.isArray(parsed) ? parsed : [];
                    root.snapshotsError = "";
                } catch (e) {
                    root.snapshotsError = "Failed to parse snapshots output.";
                }
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                snapshotsProc.errBuf = (text || "").trim();
            }
        }
        onStarted: {
            snapshotsProc.errBuf = "";
        }
        onExited: function(exitCode) {
            root.snapshotsLoading = false;
            if (exitCode !== 0 && !root.snapshotsError) {
                root.snapshotsError = snapshotsProc.errBuf || ("Failed to list snapshots (exit " + exitCode + ").");
            }
        }
    }

    Process {
        id: browseProc
        property int seq: 0
        property string kind: ""
        property string cacheKey: ""
        property string errBuf: ""
        onStarted: {
            browseProc.seq = root.activeBrowseReqSeq;
            browseProc.kind = root.activeBrowseKind;
            browseProc.cacheKey = root.activeBrowseCacheKey;
            browseProc.errBuf = "";
        }
        stdout: StdioCollector {
            onStreamFinished: {
                if (browseProc.seq !== root.browseReqSeq) return;
                var txt = (text || "").trim();
                if (!txt) return;
                try {
                    var data = JSON.parse(txt);
                    var entries = Array.isArray(data.entries) ? data.entries : [];
                    var total = Number(data.totalCount || entries.length);
                    var truncated = Boolean(data.truncated);
                    root.browseEntries = entries;
                    root.browseTotalCount = total;
                    root.browseTruncated = truncated;
                    root.browseError = "";
                    if (browseProc.kind === "ls" && browseProc.cacheKey) {
                        var nextCache = RestoreModel.cloneMap(root.browseCache);
                        nextCache[browseProc.cacheKey] = {
                            entries: entries,
                            totalCount: total,
                            truncated: truncated
                        };
                        root.browseCache = nextCache;
                    }
                } catch (e) {
                    root.browseError = "Failed to parse directory listing.";
                }
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                if (browseProc.seq === root.browseReqSeq) {
                    browseProc.errBuf = (text || "").trim();
                }
            }
        }
        onExited: function(exitCode) {
            if (browseProc.seq !== root.browseReqSeq) return;
            root.browseLoading = false;
            if (exitCode !== 0 && !root.browseError) {
                root.browseError = browseProc.errBuf || ("Failed to browse snapshot (exit " + exitCode + ").");
            }
        }
    }

    Process {
        id: dryRunProc
        property string errBuf: ""
        onStarted: {
            dryRunProc.errBuf = "";
        }
        stdout: StdioCollector {
            onStreamFinished: {
                var lines = (text || "").trim().split("\n");
                var parsed = null;
                for (var i = lines.length - 1; i >= 0; i--) {
                    var ln = lines[i].trim();
                    if (!ln) continue;
                    try {
                        var obj = JSON.parse(ln);
                        if (obj && (obj.message_type === "result" || obj.message_type === "summary")) {
                            parsed = obj;
                            break;
                        }
                    } catch (e) {
                        // skip non-JSON line
                    }
                }
                if (parsed) {
                    if (parsed.message_type === "result" && parsed.ok === false) {
                        root.dryRunError = String(parsed.error || "Dry run failed.");
                    } else {
                        root.dryRunResult = parsed;
                    }
                }
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                dryRunProc.errBuf = (text || "").trim();
            }
        }
        onExited: function(exitCode) {
            root.dryRunRunning = false;
            if (exitCode !== 0 && !root.dryRunError) {
                root.dryRunError = dryRunProc.errBuf || ("Dry run failed (exit " + exitCode + ").");
            }
        }
    }

    Process {
        id: restoreProc
        property string errBuf: ""
        onStarted: {
            restoreProc.errBuf = "";
        }
        stdout: SplitParser {
            onRead: function(line) {
                root.handleRestoreJsonLine(line);
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                restoreProc.errBuf = (text || "").trim();
            }
        }
        onExited: function(exitCode) {
            restoreCancelFallback.stop();
            root.restoreRunning = false;
            root.restoreCancelling = false;
            if (!root.restoreGotResultLine) {
                if (root.restoreCancelled) {
                    root.restoreResult = {
                        ok: false,
                        dryRun: false,
                        target: root.restoreDestMode === "original" ? root.snapshotRootFor(root.selectedSnapshot) : root.restoreTargetPath,
                        error: "Restore cancelled."
                    };
                } else if (exitCode === 0) {
                    root.restoreResult = {
                        ok: true,
                        dryRun: false,
                        target: root.restoreDestMode === "original" ? root.snapshotRootFor(root.selectedSnapshot) : root.restoreTargetPath,
                        filesRestored: root.restoreFilesDone,
                        bytesRestored: root.restoreBytesDone
                    };
                } else {
                    root.restoreResult = {
                        ok: false,
                        dryRun: false,
                        target: root.restoreDestMode === "original" ? root.snapshotRootFor(root.selectedSnapshot) : root.restoreTargetPath,
                        error: restoreProc.errBuf || ("Restore exited with code " + exitCode + ".")
                    };
                }
            }
            root.restoreCancelled = false;
            root.restoreStep = "done";
        }
    }

    Timer {
        id: restoreCancelFallback
        interval: 8000
        repeat: false
        onTriggered: {
            if (restoreProc.running) {
                restoreProc.running = false;
            }
        }
    }

    Timer {
        interval: root.refreshIntervalSec * 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refreshStatus()
    }

    Timer {
        id: refreshSoonTimer
        interval: 1500
        repeat: false
        onTriggered: root.refreshStatus()
    }

    Component.onCompleted: refreshStatus()

    BarIconButton {
        id: button
        anchors.fill: parent
        bar: root.bar
        iconComponent: Component { Item {} }

        Text {
            x: root.isVertical
               ? (button.width - width) / 2
               : (root.fixedEdge === "start" ? Style.space(6)
                  : (root.fixedEdge === "end" ? button.width - width - Style.space(6)
                     : (button.width - width) / 2))
            y: root.isVertical
               ? (root.fixedEdge === "start" ? Style.space(6)
                  : (root.fixedEdge === "end" ? button.height - height - Style.space(6)
                     : (button.height - height) / 2))
               : (button.height - height) / 2
            textFormat: Text.PlainText
            text: "󰅟"
            color: root.indicatorColor()
            font.family: root.fontFamily
            font.pixelSize: root.iconPixelSize
            verticalAlignment: Text.AlignVCenter
            horizontalAlignment: Text.AlignHCenter
        }

        onPressed: function(buttonCode) {
            if (buttonCode === Qt.RightButton) root.runInTerminal("log");
            else root.togglePanel();
        }
    }

    KeyboardPanel {
        id: panel
        anchorItem: button
        owner: root
        bar: root.bar
        open: root.opened
        focusTarget: keyCatcher
        contentWidth: panel.fittedContentWidth(Style.space(root.panelView === "restore" ? 460 : 320))
        contentHeight: panel.fittedContentHeight((root.panelView === "restore" ? restoreView.implicitHeight : contentCol.implicitHeight) + Style.space(28), Style.space(580))

        PanelKeyCatcher {
            id: keyCatcher
            anchors.fill: parent
            blocked: root.panelView === "restore" && restoreView.hasTextFocus
            onCloseRequested: {
                if (root.panelView === "restore") {
                    restoreView.handleEscape();
                } else {
                    root.close();
                }
            }
            onTabRequested: function(direction) { root.switchPanel(direction); }
            onTextKey: function(t) {
                if (root.panelView === "overview" && t.toLowerCase() === "r") {
                    root.refreshStatus();
                }
            }

            ColumnLayout {
                id: contentCol
                visible: root.panelView === "overview"
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: Style.space(14)
                spacing: Style.space(10)

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Style.space(8)

                    Text {
                        textFormat: Text.PlainText
                        text: "󰅟"
                        color: root.indicatorColor()
                        font.family: root.fontFamily
                        font.pixelSize: 18
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        Text {
                            textFormat: Text.PlainText
                            text: "Google Drive Backup"
                            color: root.foreground
                            font.family: root.fontFamily
                            font.pixelSize: 14
                            font.bold: true
                        }
                        Text {
                            textFormat: Text.PlainText
                            text: root.statusHeadline()
                            color: root.indicatorColor()
                            font.family: root.fontFamily
                            font.pixelSize: 11
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: root.surfaceBorder
                }

                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    rowSpacing: 4
                    columnSpacing: 12

                    Text { textFormat: Text.PlainText; text: "Last backup"; color: root.mutedForeground; font.family: root.fontFamily; font.pixelSize: 11 }
                    Text {
                        textFormat: Text.PlainText
                        text: root.statusData.lastSuccess ? (root.formatAge(root.statusData.hoursSinceSuccess) + " ago") : "Never"
                        color: root.foreground
                        font.family: root.fontFamily
                        font.pixelSize: 11
                        Layout.alignment: Qt.AlignRight
                    }

                    Text { textFormat: Text.PlainText; text: "Snapshot"; color: root.mutedForeground; font.family: root.fontFamily; font.pixelSize: 11 }
                    Text {
                        textFormat: Text.PlainText
                        text: root.statusData.snapshotId ? root.statusData.snapshotId : "—"
                        color: root.foreground
                        font.family: "monospace"
                        font.pixelSize: 11
                        Layout.alignment: Qt.AlignRight
                    }

                    Text { textFormat: Text.PlainText; text: "Changed / Added"; color: root.mutedForeground; font.family: root.fontFamily; font.pixelSize: 11 }
                    Text {
                        textFormat: Text.PlainText
                        text: (root.statusData.filesChanged !== null && root.statusData.filesChanged !== undefined)
                              ? (root.statusData.filesChanged + " files · " + root.formatBytes(root.statusData.bytesAdded))
                              : "—"
                        color: root.foreground
                        font.family: root.fontFamily
                        font.pixelSize: 11
                        Layout.alignment: Qt.AlignRight
                    }

                    Text { textFormat: Text.PlainText; text: "Target"; color: root.mutedForeground; font.family: root.fontFamily; font.pixelSize: 11 }
                    Text {
                        textFormat: Text.PlainText
                        text: root.statusData.repository || "—"
                        color: root.foreground
                        font.family: root.fontFamily
                        font.pixelSize: 11
                        elide: Text.ElideMiddle
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignRight
                    }
                }

                Rectangle {
                    visible: !!root.statusData.lastError
                    Layout.fillWidth: true
                    implicitHeight: errText.implicitHeight + 12
                    radius: 6
                    color: Qt.rgba(root.urgent.r, root.urgent.g, root.urgent.b, 0.16)
                    border.color: root.urgent
                    border.width: 1

                    Text {
                        id: errText
                        anchors.fill: parent
                        anchors.margins: 6
                        textFormat: Text.PlainText
                        text: root.statusData.lastError || ""
                        color: root.urgent
                        font.family: root.fontFamily
                        font.pixelSize: 10
                        wrapMode: Text.Wrap
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: root.surfaceBorder
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            textFormat: Text.PlainText
                            text: "Schedule"
                            color: root.mutedForeground
                            font.family: root.fontFamily
                            font.pixelSize: 11
                            font.bold: true
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            textFormat: Text.PlainText
                            text: root.scheduleLabel()
                            color: root.foreground
                            font.family: root.fontFamily
                            font.pixelSize: 11
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        Repeater {
                            model: [
                                { id: "hourly", label: "1h" },
                                { id: "every-6h", label: "6h" },
                                { id: "daily", label: "Daily" },
                                { id: "weekly", label: "Weekly" },
                                { id: "manual", label: "Off" }
                            ]
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool active: (root.statusData.schedule || "daily") === modelData.id
                                Layout.fillWidth: true
                                Layout.preferredHeight: 24
                                radius: 5
                                color: active ? root.foreground : "transparent"
                                border.color: active ? root.foreground : root.surfaceBorder
                                border.width: 1

                                Text {
                                    anchors.centerIn: parent
                                    textFormat: Text.PlainText
                                    text: parent.modelData.label
                                    color: parent.active ? root.surfaceBackground : root.foreground
                                    font.family: root.fontFamily
                                    font.pixelSize: 10
                                    font.bold: parent.active
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.applySchedule(parent.modelData.id, null, null)
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        visible: (root.statusData.schedule || "daily") === "daily" || root.statusData.schedule === "weekly"

                        Text {
                            textFormat: Text.PlainText
                            text: "Time"
                            color: root.mutedForeground
                            font.family: root.fontFamily
                            font.pixelSize: 11
                        }
                        Item { Layout.fillWidth: true }

                        Rectangle {
                            Layout.preferredWidth: 26
                            Layout.preferredHeight: 22
                            radius: 5
                            color: "transparent"
                            border.color: root.surfaceBorder
                            border.width: 1
                            Text {
                                anchors.centerIn: parent
                                textFormat: Text.PlainText
                                text: "−"
                                color: root.foreground
                                font.family: root.fontFamily
                                font.pixelSize: 12
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.shiftScheduleHour(-1)
                            }
                        }

                        Text {
                            textFormat: Text.PlainText
                            text: root.statusData.scheduleTime || "03:00"
                            color: root.foreground
                            font.family: "monospace"
                            font.pixelSize: 11
                            Layout.preferredWidth: 44
                            horizontalAlignment: Text.AlignHCenter
                        }

                        Rectangle {
                            Layout.preferredWidth: 26
                            Layout.preferredHeight: 22
                            radius: 5
                            color: "transparent"
                            border.color: root.surfaceBorder
                            border.width: 1
                            Text {
                                anchors.centerIn: parent
                                textFormat: Text.PlainText
                                text: "+"
                                color: root.foreground
                                font.family: root.fontFamily
                                font.pixelSize: 12
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.shiftScheduleHour(1)
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 3
                        visible: root.statusData.schedule === "weekly"

                        Repeater {
                            model: ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
                            delegate: Rectangle {
                                required property string modelData
                                readonly property bool active: (root.statusData.scheduleWeekday || "Sun") === modelData
                                Layout.fillWidth: true
                                Layout.preferredHeight: 22
                                radius: 4
                                color: active ? root.foreground : "transparent"
                                border.color: active ? root.foreground : root.surfaceBorder
                                border.width: 1

                                Text {
                                    anchors.centerIn: parent
                                    textFormat: Text.PlainText
                                    text: parent.modelData.slice(0, 2)
                                    color: parent.active ? root.surfaceBackground : root.foreground
                                    font.family: root.fontFamily
                                    font.pixelSize: 9
                                    font.bold: parent.active
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.applySchedule("weekly", null, parent.modelData)
                                }
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    visible: root.statusData.configured

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 30
                        radius: 6
                        color: root.foreground
                        opacity: root.statusData.state === "running" ? 0.5 : 1.0
                        Text {
                            anchors.centerIn: parent
                            textFormat: Text.PlainText
                            text: root.statusData.state === "running" ? "Running…" : "Back up now"
                            color: root.surfaceBackground
                            font.family: root.fontFamily
                            font.pixelSize: 12
                            font.bold: true
                        }
                        MouseArea {
                            anchors.fill: parent
                            enabled: root.statusData.state !== "running"
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.runInBackground(["backup"])
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 30
                        radius: 6
                        color: "transparent"
                        border.color: root.surfaceBorder
                        border.width: 1
                        Text {
                            anchors.centerIn: parent
                            textFormat: Text.PlainText
                            text: "Dry run"
                            color: root.foreground
                            font.family: root.fontFamily
                            font.pixelSize: 12
                        }
                        MouseArea {
                            anchors.fill: parent
                            enabled: root.statusData.state !== "running"
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.runInBackground(["backup", "--dry-run"])
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 28
                        radius: 6
                        color: "transparent"
                        border.color: root.surfaceBorder
                        border.width: 1
                        Text {
                            anchors.centerIn: parent
                            textFormat: Text.PlainText
                            text: "View log"
                            color: root.foreground
                            font.family: root.fontFamily
                            font.pixelSize: 11
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.runInTerminal("log")
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 28
                        radius: 6
                        color: "transparent"
                        border.color: root.restoreRunning ? root.okColor : root.surfaceBorder
                        border.width: 1
                        Text {
                            anchors.centerIn: parent
                            textFormat: Text.PlainText
                            text: !root.statusData.configured
                                ? "Run setup"
                                : (root.restoreCancelling
                                    ? "Cancelling…"
                                    : (root.restoreRunning
                                        ? ("Restoring " + Math.round(root.restorePercent * 100) + "%")
                                        : "Restore…"))
                            color: !root.statusData.configured
                                ? root.warnColor
                                : (root.restoreRunning ? root.okColor : root.foreground)
                            font.family: root.fontFamily
                            font.pixelSize: 11
                            font.bold: !root.statusData.configured || root.restoreRunning
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (root.statusData.configured) {
                                    root.openRestoreView();
                                } else {
                                    root.runInTerminal("setup");
                                }
                            }
                        }
                    }
                }
            }

            RestoreView {
                id: restoreView
                visible: root.panelView === "restore"
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: Style.space(14)

                foreground: root.foreground
                mutedForeground: root.mutedForeground
                surfaceBackground: root.surfaceBackground
                surfaceBorder: root.surfaceBorder
                urgent: root.urgent
                okColor: root.okColor
                warnColor: root.warnColor
                fontFamily: root.fontFamily

                step: root.restoreStep
                backStepFromConfirm: root.restoreBackStep
                snapshots: root.snapshotsList
                snapshotsLoading: root.snapshotsLoading
                snapshotsError: root.snapshotsError
                selectedSnapshot: root.selectedSnapshot
                currentDir: root.currentBrowseDir
                browseEntries: root.browseEntries
                browseTotalCount: root.browseTotalCount
                browseTruncated: root.browseTruncated
                browseLoading: root.browseLoading
                browseError: root.browseError
                searchActive: root.searchActive
                searchQuery: root.searchQuery
                selectedMap: root.selectedPathsMap
                destMode: root.restoreDestMode
                targetPath: root.restoreTargetPath
                overwritePolicy: root.restoreOverwrite
                dryRunRunning: root.dryRunRunning
                dryRunResult: root.dryRunResult
                dryRunError: root.dryRunError
                restoreRunning: root.restoreRunning
                restoreCancelling: root.restoreCancelling
                restorePercent: root.restorePercent
                restoreFilesDone: root.restoreFilesDone
                restoreFilesTotal: root.restoreFilesTotal
                restoreBytesDone: root.restoreBytesDone
                restoreBytesTotal: root.restoreBytesTotal
                restoreResult: root.restoreResult

                onBackToOverview: root.panelView = "overview"
                onRefreshSnapshots: root.loadSnapshots()
                onSelectSnapshot: function(snap, fullRestoreDirectly) {
                    root.selectSnapshotForRestore(snap, fullRestoreDirectly);
                }
                onNavigateDir: function(dir) {
                    root.navigateSnapshotDir(dir);
                }
                onRunDeepSearch: function(query) {
                    root.runSnapshotSearch(query);
                }
                onClearDeepSearch: {
                    root.navigateSnapshotDir(root.currentBrowseDir);
                }
                onToggleEntry: function(entry) {
                    root.selectedPathsMap = RestoreModel.toggleSelection(root.selectedPathsMap, entry);
                    root.dryRunResult = null;
                    root.dryRunError = "";
                }
                onRemoveSelectedPath: function(path) {
                    root.selectedPathsMap = RestoreModel.removeSelection(root.selectedPathsMap, path);
                    root.dryRunResult = null;
                    root.dryRunError = "";
                }
                onClearSelection: {
                    root.selectedPathsMap = ({});
                    root.dryRunResult = null;
                    root.dryRunError = "";
                }
                onGoToStep: function(nextStep) {
                    if (nextStep === "confirm" && root.restoreStep === "browse") {
                        root.restoreBackStep = "browse";
                    }
                    if (nextStep !== "confirm") {
                        root.dryRunResult = null;
                        root.dryRunError = "";
                    }
                    root.restoreStep = nextStep;
                }
                onUpdateDestMode: function(mode) {
                    root.restoreDestMode = mode;
                    root.dryRunResult = null;
                    root.dryRunError = "";
                }
                onUpdateTargetPath: function(path) {
                    root.restoreTargetPath = path;
                    root.dryRunResult = null;
                    root.dryRunError = "";
                }
                onUpdateOverwritePolicy: function(policy) {
                    root.restoreOverwrite = policy;
                    root.dryRunResult = null;
                    root.dryRunError = "";
                }
                onRunDryRun: root.startDryRun()
                onStartRestore: root.startRestoreJob()
                onCancelRestore: root.cancelRestoreJob()
                onOpenFolder: function(path) {
                    root.openTargetFolder(path);
                }
                onOpenLog: root.runInTerminal("log")
                onFinishRestore: {
                    root.restoreResult = null;
                    root.restoreStep = "snapshots";
                    root.panelView = "overview";
                }
                onReleaseTextFocus: {
                    Qt.callLater(function() { keyCatcher.forceActiveFocus(); });
                }
            }
        }
    }
}
