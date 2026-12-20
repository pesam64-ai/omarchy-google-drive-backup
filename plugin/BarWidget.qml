import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

Item {
    id: root

    property var widgetConfig: ({})
    property color barForeground: "#cdd6f4"
    property color surfaceBackground: "#1e1e2e"
    property color surfaceBorder: "#45475a"
    property color mutedForeground: "#a6adc8"
    property color accentColor: "#89b4fa"
    property color okColor: "#a6e3a1"
    property color warnColor: "#f9e2af"
    property color errorColor: "#f38ba8"

    property int refreshIntervalSec: (widgetConfig && widgetConfig.refreshIntervalSec) ? widgetConfig.refreshIntervalSec : 60
    property string terminalCmd: (widgetConfig && widgetConfig.terminal) ? widgetConfig.terminal : "xdg-terminal-exec"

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

    property bool popupOpen: false
    property string backupCmd: "omarchy-gdrive-backup"

    width: pillRow.implicitWidth + 12
    height: parent ? parent.height : 28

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
        if (s === "running") return accentColor;
        if (s === "error") return errorColor;
        if (!statusData.configured) return warnColor;
        if (statusData.stale) return warnColor;
        if (s === "ok") return okColor;
        return barForeground;
    }

    function indicatorLabel() {
        var s = statusData.state;
        if (s === "running") return "…";
        if (s === "error") return "!";
        if (!statusData.configured) return "?";
        return formatAge(statusData.hoursSinceSuccess);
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
        popupOpen = false;
        termProc.command = [terminalCmd, "bash", "-lc", backupCmd + " " + subcmd + "; echo; read -r -p 'Press Enter to close...' _"];
        termProc.running = false;
        termProc.running = true;
    }

    function refreshStatus() {
        if (!statusProc.running) {
            statusProc.running = true;
        }
    }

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
        id: termProc
        onExited: root.refreshStatus()
    }

    Timer {
        interval: Math.max(5, root.refreshIntervalSec) * 1000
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

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        hoverEnabled: true
        onClicked: {
            root.refreshStatus();
            root.popupOpen = !root.popupOpen;
        }
    }

    Row {
        id: pillRow
        anchors.centerIn: parent
        spacing: 5

        Text {
            text: "󰅟"
            color: root.indicatorColor()
            font.pixelSize: 14
            anchors.verticalCenter: parent.verticalCenter
        }

        Text {
            text: root.indicatorLabel()
            color: root.barForeground
            font.pixelSize: 12
            font.family: "monospace"
            anchors.verticalCenter: parent.verticalCenter
        }
    }

    PopupWindow {
        id: popup
        visible: root.popupOpen
        anchor.item: root
        anchor.edges: Edges.Bottom
        anchor.gravity: Edges.Bottom
        color: "transparent"
        implicitWidth: 320
        implicitHeight: card.implicitHeight

        Rectangle {
            id: card
            width: 320
            implicitHeight: contentCol.implicitHeight + 28
            radius: 10
            color: root.surfaceBackground
            border.color: root.surfaceBorder
            border.width: 1

            ColumnLayout {
                id: contentCol
                anchors.fill: parent
                anchors.margins: 14
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Text {
                        text: "󰅟"
                        color: root.indicatorColor()
                        font.pixelSize: 18
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        Text {
                            text: "Google Drive Backup"
                            color: root.barForeground
                            font.pixelSize: 14
                            font.bold: true
                        }
                        Text {
                            text: root.statusHeadline()
                            color: root.indicatorColor()
                            font.pixelSize: 11
                        }
                    }

                    Rectangle {
                        width: 24
                        height: 24
                        radius: 6
                        color: "transparent"
                        Text {
                            anchors.centerIn: parent
                            text: "✕"
                            color: root.mutedForeground
                            font.pixelSize: 12
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.popupOpen = false
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: 1
                    color: root.surfaceBorder
                }

                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    rowSpacing: 4
                    columnSpacing: 12

                    Text { text: "Last backup"; color: root.mutedForeground; font.pixelSize: 11 }
                    Text {
                        text: root.statusData.lastSuccess ? (root.formatAge(root.statusData.hoursSinceSuccess) + " ago") : "Never"
                        color: root.barForeground
                        font.pixelSize: 11
                        Layout.alignment: Qt.AlignRight
                    }

                    Text { text: "Snapshot"; color: root.mutedForeground; font.pixelSize: 11 }
                    Text {
                        text: root.statusData.snapshotId ? root.statusData.snapshotId : "—"
                        color: root.barForeground
                        font.pixelSize: 11
                        font.family: "monospace"
                        Layout.alignment: Qt.AlignRight
                    }

                    Text { text: "Changed / Added"; color: root.mutedForeground; font.pixelSize: 11 }
                    Text {
                        text: (root.statusData.filesChanged !== null && root.statusData.filesChanged !== undefined)
                              ? (root.statusData.filesChanged + " files · " + root.formatBytes(root.statusData.bytesAdded))
                              : "—"
                        color: root.barForeground
                        font.pixelSize: 11
                        Layout.alignment: Qt.AlignRight
                    }

                    Text { text: "Target"; color: root.mutedForeground; font.pixelSize: 11 }
                    Text {
                        text: root.statusData.repository || "—"
                        color: root.barForeground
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
                    color: "#33f38ba8"
                    border.color: root.errorColor
                    border.width: 1

                    Text {
                        id: errText
                        anchors.fill: parent
                        anchors.margins: 6
                        text: root.statusData.lastError || ""
                        color: root.errorColor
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
                        height: 30
                        radius: 6
                        color: root.accentColor
                        opacity: root.statusData.state === "running" ? 0.5 : 1.0
                        Text {
                            anchors.centerIn: parent
                            text: root.statusData.state === "running" ? "Running…" : "Back up now"
                            color: "#11111b"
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
                        height: 30
                        radius: 6
                        color: "transparent"
                        border.color: root.surfaceBorder
                        border.width: 1
                        Text {
                            anchors.centerIn: parent
                            text: "Dry run"
                            color: root.barForeground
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
                        height: 28
                        radius: 6
                        color: "transparent"
                        border.color: root.surfaceBorder
                        border.width: 1
                        Text {
                            anchors.centerIn: parent
                            text: "View log"
                            color: root.barForeground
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
                        height: 28
                        radius: 6
                        color: "transparent"
                        border.color: root.surfaceBorder
                        border.width: 1
                        Text {
                            anchors.centerIn: parent
                            text: root.statusData.configured ? "Snapshots" : "Run setup"
                            color: root.statusData.configured ? root.barForeground : root.warnColor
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
