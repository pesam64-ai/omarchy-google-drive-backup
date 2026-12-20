import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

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
    readonly property string backupCmd: "omarchy-gdrive-backup"
    readonly property real iconPixelSize: (Style.bar && Style.bar.iconSize > 0) ? Style.bar.iconSize : 14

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
        dryRun: false
    })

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
        if (s === "running") return foreground;
        if (s === "error") return urgent;
        if (!statusData.configured) return warnColor;
        if (statusData.stale) return warnColor;
        if (s === "ok") return okColor;
        return mutedForeground;
    }

    function statusHeadline() {
        var s = statusData.state;
        if (s === "running") return "Backup running…";
        if (s === "error") return "Last backup failed";
        if (!statusData.configured) return "Setup required";
        if (statusData.stale) return "Backup is stale";
        if (s === "ok") return "Backed up";
        return "Ready";
    }

    function runInBackground(args) {
        actionProc.command = [backupCmd].concat(args);
        actionProc.running = false;
        actionProc.running = true;
        refreshSoonTimer.restart();
    }

    function runInTerminal(subcmd) {
        root.close();
        Quickshell.execDetached([
            terminalCmd, "bash", "-lc",
            backupCmd + " " + subcmd + "; echo; read -r -p 'Press Enter to close...' _"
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
        contentWidth: panel.fittedContentWidth(Style.space(320))
        contentHeight: panel.fittedContentHeight(contentCol.implicitHeight + Style.space(28), Style.space(420))

        PanelKeyCatcher {
            id: keyCatcher
            anchors.fill: parent
            onCloseRequested: root.close()
            onTabRequested: function(direction) { root.switchPanel(direction); }
            onTextKey: function(t) {
                if (t.toLowerCase() === "r") root.refreshStatus();
            }

            ColumnLayout {
                id: contentCol
                anchors.fill: parent
                anchors.margins: Style.space(14)
                spacing: Style.space(10)

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Style.space(8)

                    Text {
                        text: "󰅟"
                        color: root.indicatorColor()
                        font.family: root.fontFamily
                        font.pixelSize: 18
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        Text {
                            text: "Google Drive Backup"
                            color: root.foreground
                            font.family: root.fontFamily
                            font.pixelSize: 14
                            font.bold: true
                        }
                        Text {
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

                    Text { text: "Last backup"; color: root.mutedForeground; font.family: root.fontFamily; font.pixelSize: 11 }
                    Text {
                        text: root.statusData.lastSuccess ? (root.formatAge(root.statusData.hoursSinceSuccess) + " ago") : "Never"
                        color: root.foreground
                        font.family: root.fontFamily
                        font.pixelSize: 11
                        Layout.alignment: Qt.AlignRight
                    }

                    Text { text: "Snapshot"; color: root.mutedForeground; font.family: root.fontFamily; font.pixelSize: 11 }
                    Text {
                        text: root.statusData.snapshotId ? root.statusData.snapshotId : "—"
                        color: root.foreground
                        font.family: "monospace"
                        font.pixelSize: 11
                        Layout.alignment: Qt.AlignRight
                    }

                    Text { text: "Changed / Added"; color: root.mutedForeground; font.family: root.fontFamily; font.pixelSize: 11 }
                    Text {
                        text: (root.statusData.filesChanged !== null && root.statusData.filesChanged !== undefined)
                              ? (root.statusData.filesChanged + " files · " + root.formatBytes(root.statusData.bytesAdded))
                              : "—"
                        color: root.foreground
                        font.family: root.fontFamily
                        font.pixelSize: 11
                        Layout.alignment: Qt.AlignRight
                    }

                    Text { text: "Target"; color: root.mutedForeground; font.family: root.fontFamily; font.pixelSize: 11 }
                    Text {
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
                        text: root.statusData.lastError || ""
                        color: root.urgent
                        font.family: root.fontFamily
                        font.pixelSize: 10
                        wrapMode: Text.Wrap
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
                        border.color: root.surfaceBorder
                        border.width: 1
                        Text {
                            anchors.centerIn: parent
                            text: root.statusData.configured ? "Snapshots" : "Run setup"
                            color: root.statusData.configured ? root.foreground : root.warnColor
                            font.family: root.fontFamily
                            font.pixelSize: 11
                            font.bold: !root.statusData.configured
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.runInTerminal(root.statusData.configured ? "snapshots" : "setup")
                        }
                    }
                }
            }
        }
    }
}
