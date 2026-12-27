// Managed-By: omarchy-google-drive-backup
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "RestoreModel.js" as RestoreModel

ColumnLayout {
    id: root

    // Theme tokens (passed from BarWidget.qml)
    property color foreground: Commons.Color.foreground
    property color mutedForeground: Qt.darker(foreground, 1.5)
    property color surfaceBackground: Commons.Color.background
    property color surfaceBorder: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.18)
    property color urgent: Commons.Color.urgent
    property color okColor: "#a6e3a1"
    property color warnColor: "#f9e2af"
    property string fontFamily: Style.font.family

    // Restore state (owned by BarWidget.qml so it persists across panel closes)
    property string step: "snapshots" // "snapshots" | "browse" | "confirm" | "running" | "done"
    property string backStepFromConfirm: "browse"

    property var snapshots: []
    property bool snapshotsLoading: false
    property string snapshotsError: ""

    property var selectedSnapshot: null

    property string currentDir: "/"
    property var browseEntries: []
    property int browseTotalCount: 0
    property bool browseTruncated: false
    property bool browseLoading: false
    property string browseError: ""

    property bool searchActive: false
    property string searchQuery: ""

    property var selectedMap: ({})

    property string destMode: "safe" // "safe" | "original"
    property string targetPath: ""
    property string overwritePolicy: "never" // "never" | "if-newer" | "always"

    property bool dryRunRunning: false
    property var dryRunResult: null
    property string dryRunError: ""

    property bool restoreRunning: false
    property bool restoreCancelling: false
    property real restorePercent: 0
    property int restoreFilesDone: 0
    property int restoreFilesTotal: 0
    property real restoreBytesDone: 0
    property real restoreBytesTotal: 0
    property var restoreResult: null

    // Local UI state
    property bool confirmOverwriteArmed: false

    readonly property bool hasTextFocus: (searchInput && searchInput.activeFocus) || (targetInput && targetInput.activeFocus)
    readonly property string snapshotRootPath: (selectedSnapshot && selectedSnapshot.paths && selectedSnapshot.paths.length === 1)
        ? String(selectedSnapshot.paths[0])
        : ""
    readonly property var selectionInfo: RestoreModel.selectionSummary(selectedMap)
    readonly property var crumbItems: RestoreModel.breadcrumbs(currentDir, snapshotRootPath)

    readonly property var filteredEntries: {
        var items = browseEntries || [];
        if (searchActive) return items;
        var q = String(searchInput ? searchInput.text : "").trim().toLowerCase();
        if (!q) return items;
        var out = [];
        for (var i = 0; i < items.length; i++) {
            var e = items[i];
            if (e && String(e.name || "").toLowerCase().indexOf(q) !== -1) {
                out.push(e);
            }
        }
        return out;
    }

    // Signals to BarWidget.qml
    signal backToOverview()
    signal refreshSnapshots()
    signal selectSnapshot(var snap, bool fullRestoreDirectly)
    signal navigateDir(string dir)
    signal runDeepSearch(string query)
    signal clearDeepSearch()
    signal toggleEntry(var entry)
    signal removeSelectedPath(string path)
    signal clearSelection()
    signal goToStep(string nextStep)
    signal updateDestMode(string mode)
    signal updateTargetPath(string path)
    signal updateOverwritePolicy(string policy)
    signal runDryRun()
    signal startRestore()
    signal cancelRestore()
    signal openFolder(string path)
    signal openLog()
    signal finishRestore()
    signal releaseTextFocus()

    spacing: Style.space(10)

    onDestModeChanged: confirmOverwriteArmed = false
    onOverwritePolicyChanged: confirmOverwriteArmed = false
    onStepChanged: {
        confirmOverwriteArmed = false;
        if (step !== "browse" && searchInput && searchInput.activeFocus) {
            searchInput.focus = false;
        }
        if (step !== "confirm" && targetInput && targetInput.activeFocus) {
            targetInput.focus = false;
        }
    }
    onSelectedSnapshotChanged: {
        if (searchInput) searchInput.text = "";
    }

    function clearSearchInput() {
        if (searchInput) searchInput.text = "";
    }

    function handleEscape() {
        if (searchInput && searchInput.activeFocus) {
            searchInput.focus = false;
            root.releaseTextFocus();
            return true;
        }
        if (targetInput && targetInput.activeFocus) {
            targetInput.focus = false;
            root.releaseTextFocus();
            return true;
        }
        if (step === "browse" && (searchActive || (searchInput && searchInput.text.length > 0))) {
            if (searchInput) searchInput.text = "";
            if (searchActive) root.clearDeepSearch();
            return true;
        }
        if (step === "confirm") {
            root.goToStep(backStepFromConfirm === "snapshots" ? "snapshots" : "browse");
            return true;
        }
        if (step === "browse") {
            root.goToStep("snapshots");
            return true;
        }
        if (step === "done") {
            root.finishRestore();
            return true;
        }
        root.backToOverview();
        return true;
    }

    // Small helper to format parent path for search hits
    function parentLabel(fullPath) {
        var parent = RestoreModel.parentDir(fullPath);
        if (snapshotRootPath && (parent === snapshotRootPath || parent.indexOf(snapshotRootPath + "/") === 0)) {
            return "~" + parent.slice(snapshotRootPath.length);
        }
        return parent;
    }

    // =========================================================================
    // STEP 1: SNAPSHOTS LIST
    // =========================================================================
    ColumnLayout {
        visible: root.step === "snapshots"
        Layout.fillWidth: true
        spacing: Style.space(8)

        RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(8)

            Rectangle {
                Layout.preferredWidth: 26
                Layout.preferredHeight: 26
                radius: 6
                color: "transparent"
                border.color: root.surfaceBorder
                border.width: 1
                Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: "←"
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: 12
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.backToOverview()
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Text {
                    textFormat: Text.PlainText
                    text: "Restore from Snapshot"
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: 13
                    font.bold: true
                }
                Text {
                    textFormat: Text.PlainText
                    text: "Select a snapshot to browse or restore fully"
                    color: root.mutedForeground
                    font.family: root.fontFamily
                    font.pixelSize: 10
                }
            }

            Rectangle {
                Layout.preferredWidth: 26
                Layout.preferredHeight: 26
                radius: 6
                color: "transparent"
                border.color: root.surfaceBorder
                border.width: 1
                opacity: root.snapshotsLoading ? 0.5 : 1.0
                Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: "󰑐"
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: 13
                }
                MouseArea {
                    anchors.fill: parent
                    enabled: !root.snapshotsLoading
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.refreshSnapshots()
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 1
            color: root.surfaceBorder
        }

        // Loading state
        Item {
            visible: root.snapshotsLoading && (!root.snapshots || root.snapshots.length === 0)
            Layout.fillWidth: true
            Layout.preferredHeight: 110
            Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "Loading snapshots…"
                color: root.mutedForeground
                font.family: root.fontFamily
                font.pixelSize: 11
            }
        }

        // Error state
        Rectangle {
            visible: !!root.snapshotsError
            Layout.fillWidth: true
            implicitHeight: snapErrCol.implicitHeight + 14
            radius: 6
            color: Qt.rgba(root.urgent.r, root.urgent.g, root.urgent.b, 0.14)
            border.color: root.urgent
            border.width: 1

            ColumnLayout {
                id: snapErrCol
                anchors.fill: parent
                anchors.margins: 7
                spacing: 6
                Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: root.snapshotsError
                    color: root.urgent
                    font.family: root.fontFamily
                    font.pixelSize: 10
                    wrapMode: Text.Wrap
                }
                Rectangle {
                    Layout.preferredWidth: retryText.implicitWidth + 16
                    Layout.preferredHeight: 22
                    radius: 4
                    color: "transparent"
                    border.color: root.urgent
                    border.width: 1
                    Text {
                        id: retryText
                        anchors.centerIn: parent
                        textFormat: Text.PlainText
                        text: "Retry"
                        color: root.urgent
                        font.family: root.fontFamily
                        font.pixelSize: 10
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.refreshSnapshots()
                    }
                }
            }
        }

        // Empty state
        Item {
            visible: !root.snapshotsLoading && !root.snapshotsError && (!root.snapshots || root.snapshots.length === 0)
            Layout.fillWidth: true
            Layout.preferredHeight: 100
            Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "No snapshots found in repository."
                color: root.mutedForeground
                font.family: root.fontFamily
                font.pixelSize: 11
            }
        }

        // Snapshot list
        ListView {
            id: snapshotListView
            visible: root.snapshots && root.snapshots.length > 0
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(320, Math.max(60, contentHeight))
            clip: true
            spacing: 5
            boundsBehavior: Flickable.StopAtBounds
            model: root.snapshots

            delegate: Rectangle {
                required property var modelData
                width: snapshotListView.width
                height: 54
                radius: 6
                color: snapRowHover.containsMouse
                    ? Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.08)
                    : Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.03)
                border.color: root.surfaceBorder
                border.width: 1

                MouseArea {
                    id: snapRowHover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.selectSnapshot(modelData, false)
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 8
                    spacing: 8

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            Text {
                                textFormat: Text.PlainText
                                text: RestoreModel.formatShortDate(modelData.time)
                                color: root.foreground
                                font.family: root.fontFamily
                                font.pixelSize: 11
                                font.bold: true
                            }
                            Text {
                                textFormat: Text.PlainText
                                text: RestoreModel.formatRelativeAge(modelData.time)
                                color: root.mutedForeground
                                font.family: root.fontFamily
                                font.pixelSize: 10
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            Text {
                                textFormat: Text.PlainText
                                text: String(modelData.shortId || "")
                                color: root.mutedForeground
                                font.family: "monospace"
                                font.pixelSize: 10
                            }
                            Text {
                                textFormat: Text.PlainText
                                text: {
                                    var parts = [];
                                    if (modelData.hostname) parts.push(modelData.hostname);
                                    if (modelData.totalFiles !== null && modelData.totalFiles !== undefined) {
                                        parts.push(modelData.totalFiles + " files");
                                    }
                                    if (modelData.totalBytes !== null && modelData.totalBytes !== undefined) {
                                        parts.push(RestoreModel.formatBytes(modelData.totalBytes));
                                    }
                                    return parts.join(" · ");
                                }
                                color: root.mutedForeground
                                font.family: root.fontFamily
                                font.pixelSize: 10
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                    }

                    Rectangle {
                        Layout.preferredWidth: fullBtnLabel.implicitWidth + 14
                        Layout.preferredHeight: 24
                        radius: 5
                        color: fullBtnHover.containsMouse
                            ? Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.14)
                            : "transparent"
                        border.color: root.surfaceBorder
                        border.width: 1

                        Text {
                            id: fullBtnLabel
                            anchors.centerIn: parent
                            textFormat: Text.PlainText
                            text: "Full"
                            color: root.foreground
                            font.family: root.fontFamily
                            font.pixelSize: 10
                            font.bold: true
                        }
                        MouseArea {
                            id: fullBtnHover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.selectSnapshot(modelData, true)
                        }
                    }

                    Text {
                        textFormat: Text.PlainText
                        text: "›"
                        color: root.mutedForeground
                        font.family: root.fontFamily
                        font.pixelSize: 15
                    }
                }
            }
        }
    }

    // =========================================================================
    // STEP 2: BROWSE & MULTI-SELECT
    // =========================================================================
    ColumnLayout {
        visible: root.step === "browse"
        Layout.fillWidth: true
        spacing: Style.space(8)

        // Top header
        RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(6)

            Rectangle {
                Layout.preferredWidth: 26
                Layout.preferredHeight: 26
                radius: 6
                color: "transparent"
                border.color: root.surfaceBorder
                border.width: 1
                Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: "←"
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: 12
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.goToStep("snapshots")
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Text {
                    textFormat: Text.PlainText
                    text: "Browse Snapshot"
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: 13
                    font.bold: true
                }
                Text {
                    textFormat: Text.PlainText
                    text: root.selectedSnapshot
                        ? (String(root.selectedSnapshot.shortId || "") + " · " + RestoreModel.formatShortDate(root.selectedSnapshot.time))
                        : ""
                    color: root.mutedForeground
                    font.family: "monospace"
                    font.pixelSize: 10
                }
            }

            Rectangle {
                Layout.preferredWidth: restoreAllLabel.implicitWidth + 14
                Layout.preferredHeight: 24
                radius: 5
                color: "transparent"
                border.color: root.surfaceBorder
                border.width: 1
                Text {
                    id: restoreAllLabel
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: "Restore all"
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: 10
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.clearSelection();
                        root.goToStep("confirm");
                    }
                }
            }
        }

        // Breadcrumb bar
        RowLayout {
            Layout.fillWidth: true
            spacing: 4

            Rectangle {
                readonly property bool canUp: RestoreModel.normalizePath(root.currentDir) !== "/"
                Layout.preferredWidth: 24
                Layout.preferredHeight: 24
                radius: 5
                color: "transparent"
                border.color: root.surfaceBorder
                border.width: 1
                opacity: canUp ? 1.0 : 0.35
                Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: "↑"
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: 11
                }
                MouseArea {
                    anchors.fill: parent
                    enabled: parent.canUp
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (searchInput) searchInput.text = "";
                        root.navigateDir(RestoreModel.parentDir(root.currentDir));
                    }
                }
            }

            Flickable {
                Layout.fillWidth: true
                Layout.preferredHeight: 24
                contentWidth: crumbRow.implicitWidth
                contentHeight: 24
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                onContentWidthChanged: {
                    if (contentWidth > width) contentX = contentWidth - width;
                    else contentX = 0;
                }

                Row {
                    id: crumbRow
                    height: 24
                    spacing: 2

                    Repeater {
                        model: root.crumbItems
                        delegate: Row {
                            required property var modelData
                            required property int index
                            height: 24
                            spacing: 2

                            Text {
                                visible: index > 0
                                anchors.verticalCenter: parent.verticalCenter
                                textFormat: Text.PlainText
                                text: "›"
                                color: root.mutedForeground
                                font.family: root.fontFamily
                                font.pixelSize: 10
                            }

                            Rectangle {
                                readonly property bool isLast: index === (root.crumbItems.length - 1)
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.min(130, crumbLabel.implicitWidth + 10)
                                height: 22
                                radius: 4
                                color: crumbMouse.containsMouse
                                    ? Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.1)
                                    : "transparent"

                                Text {
                                    id: crumbLabel
                                    anchors.centerIn: parent
                                    width: Math.min(120, implicitWidth)
                                    textFormat: Text.PlainText
                                    text: String(modelData.label || "")
                                    color: parent.isLast ? root.foreground : root.mutedForeground
                                    font.family: root.fontFamily
                                    font.pixelSize: 10
                                    font.bold: parent.isLast
                                    elide: Text.ElideMiddle
                                }

                                MouseArea {
                                    id: crumbMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (searchInput) searchInput.text = "";
                                        if (root.searchActive) root.clearDeepSearch();
                                        root.navigateDir(modelData.path);
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // Filter / Deep Search input
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            TextField {
                id: searchInput
                Layout.fillWidth: true
                Layout.preferredHeight: 28
                verticalPadding: 4
                placeholderText: "Filter folder or Enter to search all…"
                foreground: root.foreground
                font.family: root.fontFamily
                font.pixelSize: 11

                Keys.onEscapePressed: function(event) {
                    searchInput.focus = false;
                    root.releaseTextFocus();
                    event.accepted = true;
                }
                onAccepted: {
                    var q = text.trim();
                    if (q.length > 0) {
                        searchInput.focus = false;
                        root.releaseTextFocus();
                        root.runDeepSearch(q);
                    } else if (root.searchActive) {
                        root.clearDeepSearch();
                    }
                }
            }

            Rectangle {
                Layout.preferredWidth: searchBtnText.implicitWidth + 14
                Layout.preferredHeight: 28
                radius: 5
                color: "transparent"
                border.color: root.surfaceBorder
                border.width: 1
                Text {
                    id: searchBtnText
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: root.searchActive ? "Clear" : "Search"
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: 10
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (root.searchActive) {
                            searchInput.text = "";
                            root.clearDeepSearch();
                        } else {
                            var q = searchInput.text.trim();
                            if (q.length > 0) {
                                searchInput.focus = false;
                                root.releaseTextFocus();
                                root.runDeepSearch(q);
                            }
                        }
                    }
                }
            }
        }

        // Active search banner
        RowLayout {
            visible: root.searchActive
            Layout.fillWidth: true
            spacing: 6
            Text {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: "Search results for \"" + root.searchQuery + "\"" + (root.browseTruncated ? " (showing first " + root.browseEntries.length + "+)" : " (" + root.browseTotalCount + ")")
                color: root.mutedForeground
                font.family: root.fontFamily
                font.pixelSize: 10
                elide: Text.ElideRight
            }
            Text {
                textFormat: Text.PlainText
                text: "Back to folder"
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: 10
                font.underline: true
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        searchInput.text = "";
                        root.clearDeepSearch();
                    }
                }
            }
        }

        // Entries container
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 260
            radius: 6
            color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.025)
            border.color: root.surfaceBorder
            border.width: 1
            clip: true

            Text {
                visible: root.browseLoading
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: root.searchActive ? "Searching snapshot…" : "Loading folder…"
                color: root.mutedForeground
                font.family: root.fontFamily
                font.pixelSize: 11
            }

            ColumnLayout {
                visible: !root.browseLoading && !!root.browseError
                anchors.centerIn: parent
                width: parent.width - 24
                spacing: 6
                Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: root.browseError
                    color: root.urgent
                    font.family: root.fontFamily
                    font.pixelSize: 10
                    wrapMode: Text.Wrap
                    horizontalAlignment: Text.AlignHCenter
                }
            }

            Text {
                visible: !root.browseLoading && !root.browseError && root.filteredEntries.length === 0
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: root.searchActive ? "No matching files or folders." : (root.browseEntries.length === 0 ? "Empty folder." : "No items match filter. Press Enter to search subfolders.")
                color: root.mutedForeground
                font.family: root.fontFamily
                font.pixelSize: 10
                horizontalAlignment: Text.AlignHCenter
                width: parent.width - 24
                wrapMode: Text.Wrap
            }

            ListView {
                id: browseListView
                visible: !root.browseLoading && !root.browseError && root.filteredEntries.length > 0
                anchors.fill: parent
                anchors.margins: 3
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: root.filteredEntries

                delegate: Rectangle {
                    required property var modelData
                    readonly property bool isDir: modelData.type === "dir"
                    readonly property bool isSymlink: modelData.type === "symlink"
                    readonly property bool directlySelected: RestoreModel.isDirectlySelected(root.selectedMap, modelData.path)
                    readonly property bool inherited: !directlySelected && RestoreModel.isCoveredByAncestor(root.selectedMap, modelData.path)

                    width: browseListView.width
                    height: root.searchActive ? 38 : 30
                    radius: 4
                    color: (directlySelected || inherited)
                        ? Qt.rgba(root.okColor.r, root.okColor.g, root.okColor.b, directlySelected ? 0.12 : 0.06)
                        : (rowHover.containsMouse ? Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.07) : "transparent")

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 4
                        anchors.rightMargin: 6
                        spacing: 6

                        // Checkbox hit area
                        Item {
                            Layout.preferredWidth: 24
                            Layout.preferredHeight: 24

                            Text {
                                anchors.centerIn: parent
                                textFormat: Text.PlainText
                                text: directlySelected ? "󰄲" : (inherited ? "󰡖" : "󰄱")
                                color: directlySelected ? root.okColor : (inherited ? root.mutedForeground : root.mutedForeground)
                                opacity: inherited ? 0.7 : 1.0
                                font.family: root.fontFamily
                                font.pixelSize: 14
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: inherited ? Qt.ArrowCursor : Qt.PointingHandCursor
                                onClicked: {
                                    if (!inherited) root.toggleEntry(modelData);
                                }
                            }
                        }

                        // Entry body (dir -> navigate; file -> toggle)
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 6

                            Text {
                                textFormat: Text.PlainText
                                text: isDir ? "󰉋" : (isSymlink ? "󰌷" : "󰈔")
                                color: isDir ? root.warnColor : root.mutedForeground
                                font.family: root.fontFamily
                                font.pixelSize: 13
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0

                                Text {
                                    Layout.fillWidth: true
                                    textFormat: Text.PlainText
                                    text: String(modelData.name || "")
                                    color: inherited ? root.mutedForeground : root.foreground
                                    font.family: root.fontFamily
                                    font.pixelSize: 11
                                    elide: Text.ElideMiddle
                                }
                                Text {
                                    visible: root.searchActive
                                    Layout.fillWidth: true
                                    textFormat: Text.PlainText
                                    text: root.parentLabel(modelData.path)
                                    color: root.mutedForeground
                                    font.family: root.fontFamily
                                    font.pixelSize: 9
                                    elide: Text.ElideMiddle
                                }
                            }

                            Text {
                                textFormat: Text.PlainText
                                text: isDir ? "›" : RestoreModel.formatBytes(modelData.size)
                                color: root.mutedForeground
                                font.family: isDir ? root.fontFamily : "monospace"
                                font.pixelSize: isDir ? 14 : 9
                            }

                            MouseArea {
                                id: rowHover
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (isDir) {
                                        if (searchInput) searchInput.text = "";
                                        if (root.searchActive) root.clearDeepSearch();
                                        root.navigateDir(modelData.path);
                                    } else if (!inherited) {
                                        root.toggleEntry(modelData);
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // Truncation notice for normal folder listing
        Text {
            visible: !root.searchActive && root.browseTruncated
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: "Showing first " + root.browseEntries.length + "+ items — use Search to find specific files."
            color: root.warnColor
            font.family: root.fontFamily
            font.pixelSize: 9
        }

        // Footer
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Text {
                    textFormat: Text.PlainText
                    text: root.selectionInfo.count > 0
                        ? RestoreModel.selectionLabel(root.selectedMap)
                        : "Nothing selected"
                    color: root.selectionInfo.count > 0 ? root.foreground : root.mutedForeground
                    font.family: root.fontFamily
                    font.pixelSize: 10
                    font.bold: root.selectionInfo.count > 0
                }
                Text {
                    textFormat: Text.PlainText
                    text: root.selectionInfo.count > 0
                        ? "Clear selection"
                        : "Leave empty to restore full snapshot"
                    color: root.selectionInfo.count > 0 ? root.mutedForeground : root.mutedForeground
                    font.family: root.fontFamily
                    font.pixelSize: 9
                    font.underline: root.selectionInfo.count > 0

                    MouseArea {
                        anchors.fill: parent
                        enabled: root.selectionInfo.count > 0
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.clearSelection()
                    }
                }
            }

            Rectangle {
                Layout.preferredWidth: continueText.implicitWidth + 24
                Layout.preferredHeight: 30
                radius: 6
                color: root.foreground
                Text {
                    id: continueText
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: root.selectionInfo.count > 0
                        ? ("Continue (" + root.selectionInfo.count + ") ›")
                        : "Restore full ›"
                    color: root.surfaceBackground
                    font.family: root.fontFamily
                    font.pixelSize: 11
                    font.bold: true
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.goToStep("confirm")
                }
            }
        }
    }

    // =========================================================================
    // STEP 3: CONFIRM & DESTINATION
    // =========================================================================
    ColumnLayout {
        visible: root.step === "confirm"
        Layout.fillWidth: true
        spacing: Style.space(9)

        // Header
        RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(8)

            Rectangle {
                Layout.preferredWidth: 26
                Layout.preferredHeight: 26
                radius: 6
                color: "transparent"
                border.color: root.surfaceBorder
                border.width: 1
                Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: "←"
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: 12
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.goToStep(root.backStepFromConfirm === "snapshots" ? "snapshots" : "browse")
                }
            }

            Text {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: "Confirm Restore"
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: 13
                font.bold: true
            }

            Text {
                textFormat: Text.PlainText
                text: root.selectedSnapshot ? String(root.selectedSnapshot.shortId || "") : ""
                color: root.mutedForeground
                font.family: "monospace"
                font.pixelSize: 10
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 1
            color: root.surfaceBorder
        }

        // Scope summary
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4

            Text {
                textFormat: Text.PlainText
                text: root.selectionInfo.count === 0
                    ? "Scope · Entire snapshot"
                    : ("Scope · " + RestoreModel.selectionLabel(root.selectedMap))
                color: root.mutedForeground
                font.family: root.fontFamily
                font.pixelSize: 10
                font.bold: true
            }

            Rectangle {
                visible: root.selectionInfo.count === 0
                Layout.fillWidth: true
                implicitHeight: 30
                radius: 6
                color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.04)
                border.color: root.surfaceBorder
                border.width: 1
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    textFormat: Text.PlainText
                    text: root.snapshotRootPath || "All backed-up paths"
                    color: root.foreground
                    font.family: "monospace"
                    font.pixelSize: 10
                    elide: Text.ElideMiddle
                }
            }

            Rectangle {
                visible: root.selectionInfo.count > 0
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(110, Math.max(30, selectedListView.contentHeight + 6))
                radius: 6
                color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.04)
                border.color: root.surfaceBorder
                border.width: 1
                clip: true

                ListView {
                    id: selectedListView
                    anchors.fill: parent
                    anchors.margins: 3
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    model: root.selectionInfo.items

                    delegate: RowLayout {
                        required property var modelData
                        width: selectedListView.width
                        height: 24
                        spacing: 6

                        Text {
                            Layout.leftMargin: 6
                            textFormat: Text.PlainText
                            text: modelData.type === "dir" ? "󰉋" : "󰈔"
                            color: modelData.type === "dir" ? root.warnColor : root.mutedForeground
                            font.family: root.fontFamily
                            font.pixelSize: 12
                        }
                        Text {
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: {
                                var p = String(modelData.path || "");
                                if (root.snapshotRootPath && p.indexOf(root.snapshotRootPath + "/") === 0) {
                                    return "~" + p.slice(root.snapshotRootPath.length);
                                }
                                return p;
                            }
                            color: root.foreground
                            font.family: "monospace"
                            font.pixelSize: 10
                            elide: Text.ElideMiddle
                        }
                        Rectangle {
                            Layout.preferredWidth: 20
                            Layout.preferredHeight: 20
                            Layout.rightMargin: 2
                            radius: 4
                            color: rmHover.containsMouse
                                ? Qt.rgba(root.urgent.r, root.urgent.g, root.urgent.b, 0.2)
                                : "transparent"
                            Text {
                                anchors.centerIn: parent
                                textFormat: Text.PlainText
                                text: "×"
                                color: root.mutedForeground
                                font.family: root.fontFamily
                                font.pixelSize: 12
                            }
                            MouseArea {
                                id: rmHover
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.removeSelectedPath(modelData.path)
                            }
                        }
                    }
                }
            }
        }

        // Destination mode segmented selector
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 5

            Text {
                textFormat: Text.PlainText
                text: "Destination"
                color: root.mutedForeground
                font.family: root.fontFamily
                font.pixelSize: 10
                font.bold: true
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 4

                Repeater {
                    model: [
                        { id: "safe", label: "Safe folder" },
                        { id: "original", label: "Original location" }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool active: root.destMode === modelData.id
                        Layout.fillWidth: true
                        Layout.preferredHeight: 26
                        radius: 5
                        color: active ? root.foreground : "transparent"
                        border.color: active ? root.foreground : root.surfaceBorder
                        border.width: 1

                        Text {
                            anchors.centerIn: parent
                            textFormat: Text.PlainText
                            text: modelData.label
                            color: parent.active ? root.surfaceBackground : root.foreground
                            font.family: root.fontFamily
                            font.pixelSize: 10
                            font.bold: parent.active
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.updateDestMode(modelData.id)
                        }
                    }
                }
            }
        }

        // Safe folder path input
        ColumnLayout {
            visible: root.destMode === "safe"
            Layout.fillWidth: true
            spacing: 4

            TextField {
                id: targetInput
                Layout.fillWidth: true
                Layout.preferredHeight: 28
                verticalPadding: 4
                text: root.targetPath
                placeholderText: "~/Restored/..."
                foreground: root.foreground
                font.family: "monospace"
                font.pixelSize: 10

                onTextEdited: root.updateTargetPath(text)
                Keys.onEscapePressed: function(event) {
                    targetInput.focus = false;
                    root.releaseTextFocus();
                    event.accepted = true;
                }
                onAccepted: {
                    targetInput.focus = false;
                    root.releaseTextFocus();
                }
            }

            Text {
                textFormat: Text.PlainText
                text: "Extracts into this folder without overwriting existing files."
                color: root.mutedForeground
                font.family: root.fontFamily
                font.pixelSize: 9
            }
        }

        // Original location & overwrite policy
        ColumnLayout {
            visible: root.destMode === "original"
            Layout.fillWidth: true
            spacing: 5

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 26
                radius: 5
                color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.04)
                border.color: root.surfaceBorder
                border.width: 1
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    textFormat: Text.PlainText
                    text: root.snapshotRootPath || "/"
                    color: root.foreground
                    font.family: "monospace"
                    font.pixelSize: 10
                    elide: Text.ElideMiddle
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 4

                Repeater {
                    model: [
                        { id: "never", label: "Skip existing" },
                        { id: "if-newer", label: "If newer" },
                        { id: "always", label: "Overwrite all" }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool active: root.overwritePolicy === modelData.id
                        Layout.fillWidth: true
                        Layout.preferredHeight: 24
                        radius: 5
                        color: active
                            ? (modelData.id === "always" ? root.urgent : root.foreground)
                            : "transparent"
                        border.color: active
                            ? (modelData.id === "always" ? root.urgent : root.foreground)
                            : root.surfaceBorder
                        border.width: 1

                        Text {
                            anchors.centerIn: parent
                            textFormat: Text.PlainText
                            text: modelData.label
                            color: parent.active ? root.surfaceBackground : root.foreground
                            font.family: root.fontFamily
                            font.pixelSize: 9
                            font.bold: parent.active
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.updateOverwritePolicy(modelData.id)
                        }
                    }
                }
            }

            Rectangle {
                visible: root.overwritePolicy !== "never"
                Layout.fillWidth: true
                implicitHeight: warnText.implicitHeight + 10
                radius: 5
                color: Qt.rgba(root.urgent.r, root.urgent.g, root.urgent.b, 0.14)
                border.color: root.urgent
                border.width: 1
                Text {
                    id: warnText
                    anchors.fill: parent
                    anchors.margins: 5
                    textFormat: Text.PlainText
                    text: root.overwritePolicy === "always"
                        ? "Warning: existing files at restored paths will be overwritten."
                        : "Warning: existing files older than the snapshot will be replaced."
                    color: root.urgent
                    font.family: root.fontFamily
                    font.pixelSize: 9
                    wrapMode: Text.Wrap
                }
            }
        }

        // Dry run preview banner
        Rectangle {
            visible: root.dryRunRunning || !!root.dryRunResult || !!root.dryRunError
            Layout.fillWidth: true
            implicitHeight: dryRunLabel.implicitHeight + 12
            radius: 6
            color: root.dryRunError
                ? Qt.rgba(root.urgent.r, root.urgent.g, root.urgent.b, 0.14)
                : Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.06)
            border.color: root.dryRunError ? root.urgent : root.surfaceBorder
            border.width: 1
            Text {
                id: dryRunLabel
                anchors.fill: parent
                anchors.margins: 6
                textFormat: Text.PlainText
                text: {
                    if (root.dryRunRunning) return "Calculating dry run preview…";
                    if (root.dryRunError) return root.dryRunError;
                    if (root.dryRunResult) {
                        var files = root.dryRunResult.totalFiles || root.dryRunResult.filesRestored || 0;
                        var bytes = root.dryRunResult.totalBytes || root.dryRunResult.bytesRestored || 0;
                        return "Dry run: would restore " + files + " items (" + RestoreModel.formatBytes(bytes) + ").";
                    }
                    return "";
                }
                color: root.dryRunError ? root.urgent : root.foreground
                font.family: root.fontFamily
                font.pixelSize: 10
                wrapMode: Text.Wrap
            }
        }

        // Action buttons
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 30
                radius: 6
                color: "transparent"
                border.color: root.surfaceBorder
                border.width: 1
                opacity: (root.dryRunRunning || root.restoreRunning) ? 0.5 : 1.0
                Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: root.dryRunRunning ? "Checking…" : "Dry run"
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: 11
                }
                MouseArea {
                    anchors.fill: parent
                    enabled: !root.dryRunRunning && !root.restoreRunning
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.runDryRun()
                }
            }

            Rectangle {
                readonly property bool needsConfirm: root.destMode === "original" && root.overwritePolicy !== "never"
                readonly property bool canStart: (root.destMode === "original" || String(root.targetPath || "").trim().length > 0) && !root.restoreRunning
                Layout.fillWidth: true
                Layout.preferredHeight: 30
                radius: 6
                color: root.confirmOverwriteArmed ? root.urgent : root.foreground
                opacity: canStart ? 1.0 : 0.45
                Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: root.confirmOverwriteArmed ? "Confirm overwrite" : "Restore now"
                    color: root.surfaceBackground
                    font.family: root.fontFamily
                    font.pixelSize: 11
                    font.bold: true
                }
                MouseArea {
                    anchors.fill: parent
                    enabled: parent.canStart
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (parent.needsConfirm && !root.confirmOverwriteArmed) {
                            root.confirmOverwriteArmed = true;
                        } else {
                            root.confirmOverwriteArmed = false;
                            root.startRestore();
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // STEP 4: RUNNING PROGRESS
    // =========================================================================
    ColumnLayout {
        visible: root.step === "running"
        Layout.fillWidth: true
        spacing: Style.space(10)

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                Text {
                    textFormat: Text.PlainText
                    text: root.restoreCancelling
                        ? "Cancelling restore…"
                        : ("Restoring snapshot " + (root.selectedSnapshot ? String(root.selectedSnapshot.shortId || "") : "") + "…")
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: 13
                    font.bold: true
                }
                Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: root.destMode === "original"
                        ? (root.snapshotRootPath || "/")
                        : root.targetPath
                    color: root.mutedForeground
                    font.family: "monospace"
                    font.pixelSize: 10
                    elide: Text.ElideMiddle
                }
            }
        }

        // Progress bar
        Rectangle {
            id: progressTrack
            Layout.fillWidth: true
            Layout.preferredHeight: 8
            radius: 4
            color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.12)
            clip: true

            Rectangle {
                height: parent.height
                radius: 4
                color: root.okColor
                width: Math.max(0, Math.min(parent.width, parent.width * Math.max(0, Math.min(1, root.restorePercent))))
                Behavior on width {
                    NumberAnimation {
                        duration: Style.duration(150)
                        easing.type: Easing.OutCubic
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Text {
                textFormat: Text.PlainText
                text: Math.round(Math.max(0, Math.min(1, root.restorePercent)) * 100) + "%"
                color: root.foreground
                font.family: "monospace"
                font.pixelSize: 11
                font.bold: true
            }
            Item { Layout.fillWidth: true }
            Text {
                textFormat: Text.PlainText
                text: {
                    var f = root.restoreFilesTotal > 0
                        ? (root.restoreFilesDone + " / " + root.restoreFilesTotal + " files")
                        : (root.restoreFilesDone + " files");
                    var b = root.restoreBytesTotal > 0
                        ? (RestoreModel.formatBytes(root.restoreBytesDone) + " / " + RestoreModel.formatBytes(root.restoreBytesTotal))
                        : RestoreModel.formatBytes(root.restoreBytesDone);
                    return f + " · " + b;
                }
                color: root.mutedForeground
                font.family: root.fontFamily
                font.pixelSize: 10
            }
        }

        Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: root.restoreCancelling
                ? "Stopping restic and waiting for writes to finish…"
                : "You can close this panel; the restore continues in the background."
            color: root.mutedForeground
            font.family: root.fontFamily
            font.pixelSize: 10
            wrapMode: Text.Wrap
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
                    text: "Hide panel"
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: 11
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.backToOverview()
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 28
                radius: 6
                color: "transparent"
                border.color: root.urgent
                border.width: 1
                opacity: root.restoreCancelling ? 0.5 : 1.0
                Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: root.restoreCancelling ? "Cancelling…" : "Cancel"
                    color: root.urgent
                    font.family: root.fontFamily
                    font.pixelSize: 11
                }
                MouseArea {
                    anchors.fill: parent
                    enabled: !root.restoreCancelling
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.cancelRestore()
                }
            }
        }
    }

    // =========================================================================
    // STEP 5: RESULT
    // =========================================================================
    ColumnLayout {
        visible: root.step === "done"
        Layout.fillWidth: true
        spacing: Style.space(10)

        Rectangle {
            id: resultCard
            readonly property bool ok: !!(root.restoreResult && root.restoreResult.ok)
            Layout.fillWidth: true
            implicitHeight: resultCol.implicitHeight + 20
            radius: 6
            color: ok
                ? Qt.rgba(root.okColor.r, root.okColor.g, root.okColor.b, 0.12)
                : Qt.rgba(root.urgent.r, root.urgent.g, root.urgent.b, 0.14)
            border.color: ok ? root.okColor : root.urgent
            border.width: 1

            ColumnLayout {
                id: resultCol
                anchors.fill: parent
                anchors.margins: 10
                spacing: 5

                Text {
                    textFormat: Text.PlainText
                    text: resultCard.ok ? "Restore complete" : "Restore failed"
                    color: resultCard.ok ? root.okColor : root.urgent
                    font.family: root.fontFamily
                    font.pixelSize: 13
                    font.bold: true
                }

                Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: {
                        if (!root.restoreResult) return "";
                        if (root.restoreResult.ok) {
                            return "Restored " + (root.restoreResult.filesRestored || 0)
                                + " items (" + RestoreModel.formatBytes(root.restoreResult.bytesRestored || 0) + ").";
                        }
                        return String(root.restoreResult.error || "Unknown error");
                    }
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: 10
                    wrapMode: Text.Wrap
                }

                Text {
                    visible: !!(root.restoreResult && root.restoreResult.target)
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: root.restoreResult ? String(root.restoreResult.target || "") : ""
                    color: root.mutedForeground
                    font.family: "monospace"
                    font.pixelSize: 10
                    elide: Text.ElideMiddle
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Rectangle {
                visible: !!(root.restoreResult && root.restoreResult.ok && root.restoreResult.target)
                Layout.fillWidth: true
                Layout.preferredHeight: 30
                radius: 6
                color: root.foreground
                Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: "Open folder"
                    color: root.surfaceBackground
                    font.family: root.fontFamily
                    font.pixelSize: 11
                    font.bold: true
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.openFolder(String(root.restoreResult.target || ""))
                }
            }

            Rectangle {
                visible: !(root.restoreResult && root.restoreResult.ok)
                Layout.fillWidth: true
                Layout.preferredHeight: 30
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
                    onClicked: root.openLog()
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
                    text: "Done"
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: 11
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.finishRestore()
                }
            }
        }
    }
}
