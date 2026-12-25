.pragma library
// Managed-By: omarchy-google-drive-backup

function isValidSnapshotId(id) {
    var s = String(id || "");
    if (s === "latest") return true;
    return /^[0-9a-fA-F]{4,64}$/.test(s);
}

function normalizePath(path) {
    var s = String(path || "").replace(/\/+/g, "/");
    if (!s || s === "/") return "/";
    if (s.charAt(0) !== "/") s = "/" + s;
    while (s.length > 1 && s.charAt(s.length - 1) === "/") {
        s = s.slice(0, -1);
    }
    return s;
}

function parentDir(path) {
    var p = normalizePath(path);
    if (p === "/") return "/";
    var idx = p.lastIndexOf("/");
    if (idx <= 0) return "/";
    return p.slice(0, idx);
}

function breadcrumbs(currentDir, rootPath) {
    var cur = normalizePath(currentDir || "/");
    var root = rootPath ? normalizePath(rootPath) : "";
    var crumbs = [];

    if (root && root !== "/" && (cur === root || cur.indexOf(root + "/") === 0)) {
        crumbs.push({ label: "~", path: root });
        var rest = cur.slice(root.length);
        if (rest.length > 0) {
            var parts = rest.split("/");
            var acc = root;
            for (var i = 0; i < parts.length; i++) {
                if (!parts[i]) continue;
                acc = acc + "/" + parts[i];
                crumbs.push({ label: parts[i], path: acc });
            }
        }
        return crumbs;
    }

    crumbs.push({ label: "/", path: "/" });
    if (cur !== "/") {
        var segs = cur.split("/");
        var built = "";
        for (var j = 0; j < segs.length; j++) {
            if (!segs[j]) continue;
            built = built + "/" + segs[j];
            crumbs.push({ label: segs[j], path: built });
        }
    }
    return crumbs;
}

function cloneMap(obj) {
    var next = {};
    if (!obj) return next;
    var keys = Object.keys(obj);
    for (var i = 0; i < keys.length; i++) {
        var k = keys[i];
        next[k] = obj[k];
    }
    return next;
}

function isDirectlySelected(selectedMap, path) {
    if (!selectedMap) return false;
    return !!selectedMap[normalizePath(path)];
}

function isCoveredByAncestor(selectedMap, path) {
    if (!selectedMap) return false;
    var p = normalizePath(path);
    var keys = Object.keys(selectedMap);
    for (var i = 0; i < keys.length; i++) {
        var k = keys[i];
        var entry = selectedMap[k];
        if (!entry || entry.type !== "dir") continue;
        if (k === p) continue;
        if (k === "/" && p.indexOf("/") === 0) return true;
        if (p.indexOf(k + "/") === 0) return true;
    }
    return false;
}

function toggleSelection(selectedMap, entry) {
    var next = cloneMap(selectedMap);
    if (!entry || !entry.path) return next;
    var p = normalizePath(entry.path);

    if (next[p]) {
        delete next[p];
        return next;
    }
    if (isCoveredByAncestor(next, p)) {
        return next;
    }

    var entryType = entry.type || "file";
    if (entryType === "dir") {
        var keys = Object.keys(next);
        for (var i = 0; i < keys.length; i++) {
            var k = keys[i];
            if (p === "/" ? k !== "/" : k.indexOf(p + "/") === 0) {
                delete next[k];
            }
        }
    }

    next[p] = {
        path: p,
        name: entry.name || p.split("/").pop() || p,
        type: entryType,
        size: Number(entry.size || 0)
    };
    return next;
}

function removeSelection(selectedMap, path) {
    var next = cloneMap(selectedMap);
    var p = normalizePath(path);
    if (next[p]) {
        delete next[p];
    }
    return next;
}

function selectionSummary(selectedMap) {
    var items = [];
    var folders = 0;
    var files = 0;
    if (selectedMap) {
        var keys = Object.keys(selectedMap);
        for (var i = 0; i < keys.length; i++) {
            var e = selectedMap[keys[i]];
            if (!e) continue;
            items.push(e);
            if (e.type === "dir") folders++;
            else files++;
        }
    }
    items.sort(function(a, b) {
        var ad = a.type === "dir" ? 0 : 1;
        var bd = b.type === "dir" ? 0 : 1;
        if (ad !== bd) return ad - bd;
        var ap = String(a.path || "").toLowerCase();
        var bp = String(b.path || "").toLowerCase();
        if (ap < bp) return -1;
        if (ap > bp) return 1;
        return 0;
    });
    return {
        count: items.length,
        folders: folders,
        files: files,
        items: items
    };
}

function selectionLabel(selectedMap) {
    var sum = selectionSummary(selectedMap);
    if (sum.count === 0) return "Nothing selected";
    var parts = [];
    if (sum.folders > 0) parts.push(sum.folders + (sum.folders === 1 ? " folder" : " folders"));
    if (sum.files > 0) parts.push(sum.files + (sum.files === 1 ? " file" : " files"));
    return parts.join(", ");
}

function canStripRoot(selectedMap, rootPath) {
    if (!rootPath) return false;
    var root = normalizePath(rootPath);
    if (root === "/") return false;
    if (!selectedMap) return true;
    var keys = Object.keys(selectedMap);
    for (var i = 0; i < keys.length; i++) {
        var p = normalizePath(keys[i]);
        if (p !== root && p.indexOf(root + "/") !== 0) {
            return false;
        }
    }
    return true;
}

function pad2(n) {
    return n < 10 ? ("0" + n) : String(n);
}

function defaultTargetDir(baseDir, shortId, nowDate) {
    var base = String(baseDir || "~/Restored").replace(/\s+$/, "");
    while (base.length > 1 && base.charAt(base.length - 1) === "/") {
        base = base.slice(0, -1);
    }
    var d = nowDate || new Date();
    var stamp = d.getFullYear()
        + pad2(d.getMonth() + 1)
        + pad2(d.getDate())
        + "-"
        + pad2(d.getHours())
        + pad2(d.getMinutes());
    var sid = String(shortId || "snapshot").replace(/[^0-9a-zA-Z_-]/g, "").slice(0, 12);
    if (!sid) sid = "snapshot";
    return base + "/" + sid + "-" + stamp;
}

function formatBytes(bytes) {
    if (bytes === null || bytes === undefined || isNaN(bytes)) return "—";
    var n = Number(bytes);
    if (n < 1024) return Math.round(n) + " B";
    if (n < 1048576) return (n / 1024).toFixed(1) + " KB";
    if (n < 1073741824) return (n / 1048576).toFixed(1) + " MB";
    return (n / 1073741824).toFixed(2) + " GB";
}

function formatRelativeAge(isoStr, nowMs) {
    if (!isoStr) return "—";
    var ms = Date.parse(isoStr);
    if (isNaN(ms)) return "—";
    var ref = (nowMs !== undefined && nowMs !== null) ? nowMs : Date.now();
    var diffSec = Math.max(0, Math.round((ref - ms) / 1000));
    if (diffSec < 60) return "just now";
    if (diffSec < 3600) return Math.max(1, Math.round(diffSec / 60)) + "m ago";
    if (diffSec < 172800) return Math.round(diffSec / 3600) + "h ago";
    return Math.round(diffSec / 86400) + "d ago";
}

function formatShortDate(isoStr) {
    if (!isoStr) return "Unknown date";
    var d = new Date(isoStr);
    if (isNaN(d.getTime())) return String(isoStr);
    var months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
    return months[d.getMonth()] + " " + d.getDate() + ", " + pad2(d.getHours()) + ":" + pad2(d.getMinutes());
}
