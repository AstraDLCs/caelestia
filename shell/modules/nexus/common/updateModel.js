.pragma library

var internalTypes = ["refactor", "style", "docs", "test", "build", "ci", "chore"];

function normalizeVersion(version) {
    return (version || "").replace(/^v/i, "");
}

function commitTypeName(subject) {
    var match = /^(\w+)(\([^)]*\))?!?:\s*/.exec(subject || "");
    return match ? match[1].toLowerCase() : "";
}

function strippedSubject(subject) {
    var stripped = (subject || "").replace(/^\w+(\([^)]*\))?!?:\s*/, "");
    return stripped === "" ? (subject || "") : stripped;
}

function mergeSubject(subject) {
    var match = /^Merge pull request #(\d+) from [^/]+\/(.+)$/.exec(subject || "");
    return match ? "#" + match[1] + " · " + match[2] : (subject || "");
}

// Every field is always present, so no caller needs a guard or a fallback for a
// field that happens to be missing in one of the two modes.
function entry(fields) {
    return {
        id: fields.id || "",
        label: fields.label || "",
        state: fields.state,
        title: fields.title || "",
        type: fields.type || "",
        subject: fields.subject || "",
        author: fields.author || "",
        date: fields.date || "",
        dateMs: fields.dateMs || 0,
        details: fields.details || "",
        url: fields.url || "",
        fullHash: fields.fullHash || "",
        isRelease: !!fields.isRelease,
        isMerge: !!fields.isMerge,
        tags: fields.tags || [],
        files: fields.files || [],
        fileCount: fields.fileCount || (fields.files || []).length,
        children: fields.children || [],
        childCount: fields.childCount || 0,
        prNumber: fields.prNumber || "",
        prTitle: fields.prTitle || ""
    };
}

function titleFromSlug(slug) {
    var tail = (slug || "").split("/").pop().replace(/[-_]+/g, " ").trim();
    if (tail === "")
        return "";
    return tail.charAt(0).toUpperCase() + tail.slice(1);
}

function prFromSubject(subject) {
    var text = subject || "";
    var merge = /^Merge pull request #(\d+) from [^\/]+\/(.+)$/.exec(text);
    if (merge)
        return {
            number: merge[1],
            slug: merge[2].trim(),
            title: titleFromSlug(merge[2])
        };
    var squash = /\(#(\d+)\)\s*$/.exec(text);
    if (squash) {
        var stripped = strippedSubject(text).replace(/\s*\(#\d+\)\s*$/, "").trim();
        return {
            number: squash[1],
            slug: "",
            title: stripped === "" ? "" : stripped.charAt(0).toUpperCase() + stripped.slice(1)
        };
    }
    return null;
}

var areaNames = {
    bar: "the bar",
    dashboard: "the dashboard",
    dock: "the dock",
    launcher: "the launcher",
    lock: "the lock screen",
    nexus: "settings",
    notifications: "notifications",
    osd: "the on-screen display",
    sidebar: "the sidebar",
    backgrounds: "wallpapers",
    services: "the shell services",
    utilities: "utilities",
    session: "the session screen",
    components: "shell components",
    plugin: "the shell plugin",
    scripts: "scripts",
    bin: "the updater",
    matugen: "colours",
    installer: "the installer",
    translations: "translations",
    docs: "docs",
    tests: "tests"
};

function areaForPath(path) {
    var parts = (path || "").split("/");
    if (parts.length === 0 || parts[0] === "")
        return "";
    if (parts[0] === ".github")
        return "CI";
    if (parts[0] === "shell") {
        if (parts[1] === "modules" && parts.length > 2)
            return areaNames[parts[2]] || parts[2];
        if (parts[1] === "plugin")
            return areaNames.plugin;
        if (parts[1] === "components" || parts[1] === "services" || parts[1] === "scripts" || parts[1] === "translations")
            return areaNames[parts[1]] || parts[1];
        return "the shell";
    }
    if (parts[0] === "src" && parts.length > 1)
        return areaNames[parts[1]] || parts[1];
    return areaNames[parts[0]] || parts[0];
}

function areasForPaths(paths) {
    var counts = {};
    for (var i = 0; i < (paths || []).length; i++) {
        var area = areaForPath(paths[i]);
        if (area === "")
            continue;
        counts[area] = (counts[area] || 0) + 1;
    }
    var out = [];
    for (var key in counts)
        out.push({
            area: key,
            count: counts[key]
        });
    out.sort(function(a, b) {
        if (b.count !== a.count)
            return b.count - a.count;
        return a.area < b.area ? -1 : 1;
    });
    return out;
}

function dayStart(ms) {
    if (!ms || ms <= 0)
        return 0;
    var date = new Date(ms);
    date.setHours(0, 0, 0, 0);
    return date.getTime();
}

function withDays(rows) {
    var out = [];
    var lastDay = 0;
    for (var i = 0; i < rows.length; i++) {
        var row = rows[i];
        if (row.kind === "entry" || row.kind === "pull") {
            var day = dayStart(row.entry.dateMs);
            if (day > 0 && day !== lastDay) {
                out.push({
                    kind: "day",
                    dayMs: day
                });
                lastDay = day;
            }
        }
        out.push(row);
    }
    return out;
}

function dedupeChildren(rows) {
    var seen = {};
    var out = [];
    for (var i = 0; i < rows.length; i++) {
        var row = rows[i];
        if (row.kind !== "pull" || !row.entry || !row.entry.children || row.entry.children.length === 0) {
            out.push(row);
            continue;
        }
        var kept = [];
        for (var c = 0; c < row.entry.children.length; c++) {
            var child = row.entry.children[c];
            if (seen[child.hash])
                continue;
            seen[child.hash] = true;
            kept.push(child);
        }
        out.push(kept.length === row.entry.children.length ? row : Object.assign({}, row, {
            entry: Object.assign({}, row.entry, {
                children: kept
            })
        }));
    }
    return out;
}

function copyDigest(sentence, rows) {
    var lines = [sentence];
    for (var i = 0; i < rows.length; i++) {
        var row = rows[i];
        if (row.kind === "day")
            continue;
        if (row.kind === "divider") {
            lines.push("");
            lines.push("-- your build " + (row.label || ""));
            continue;
        }
        if (row.entry === undefined || row.entry === null)
            continue;
        if (row.kind === "pull") {
            lines.push("- PR #" + row.entry.prNumber + " " + row.entry.prTitle + " (" + row.entry.childCount + " commits)");
            continue;
        }
        if (row.entry.isRelease) {
            lines.push("- " + row.entry.label + " released");
            continue;
        }
        lines.push("- " + row.entry.title);
    }
    return lines.join("\n");
}

function releaseEntries(versions, currentVersion, commits) {
    var bodies = {};
    var dates = {};
    for (var c = 0; c < commits.length; c++) {
        if (commits[c].details)
            bodies[normalizeVersion(commits[c].subject)] = commits[c].details;
        if (commits[c].dateMs)
            dates[normalizeVersion(commits[c].subject)] = commits[c].dateMs;
    }

    var current = normalizeVersion(currentVersion);
    var index = currentVersion === "unknown" ? -2 : -1;
    for (var i = 0; index !== -2 && i < versions.length; i++) {
        if (normalizeVersion(versions[i]) === current) {
            index = i;
            break;
        }
    }

    var entries = [];
    for (var v = 0; v < versions.length; v++) {
        var state;
        if (index === -2)
            state = "past";
        else if (index === -1)
            state = v === 0 ? "current" : "past";
        else if (v < index)
            state = "available";
        else if (v === index)
            state = "current";
        else
            state = "past";

        var label = normalizeVersion(versions[v]);
        entries.push(entry({
            id: versions[v],
            label: label,
            state: state,
            title: label,
            details: bodies[normalizeVersion(versions[v])] || "",
            dateMs: dates[normalizeVersion(versions[v])] || 0,
            url: "https://github.com/caelestia-kde/caelestia/releases/tag/" + versions[v],
            isRelease: true
        }));
    }
    return entries;
}

function commitEntries(commits, installedHash, offBranch) {
    var index = -1;
    if (installedHash !== "") {
        for (var i = 0; i < commits.length; i++) {
            if (commits[i].fullHash === installedHash || commits[i].hash === installedHash) {
                index = i;
                break;
            }
        }
    }

    var entries = [];
    for (var c = 0; c < commits.length; c++) {
        var commit = commits[c];
        var state;
        if (offBranch)
            state = "past";
        else if (installedHash === "")
            state = c === 0 ? "current" : "past";
        else if (index === -1)
            state = "available";
        else if (c < index)
            state = "available";
        else if (c === index)
            state = "current";
        else
            state = "past";

        var isMerge = !!commit.isMerge;
        var pr = prFromSubject(commit.subject);
        entries.push(entry({
            id: commit.hash,
            label: commit.hash,
            state: state,
            title: pr !== null && pr.title !== "" ? pr.title : (isMerge ? mergeSubject(commit.subject) : strippedSubject(commit.subject)),
            type: commitTypeName(commit.subject),
            subject: commit.subject,
            author: commit.author,
            date: commit.date,
            dateMs: commit.dateMs || 0,
            fullHash: commit.fullHash || "",
            isMerge: isMerge,
            tags: commit.tags || [],
            files: commit.files || [],
            fileCount: commit.fileCount || (commit.files || []).length,
            children: commit.children || [],
            childCount: commit.childCount || 0,
            prNumber: pr === null ? "" : pr.number,
            prTitle: pr === null ? "" : pr.title
        }));
    }
    return entries;
}

function deriveEntries(input) {
    if (input.versionSummaryMode && input.availableVersions.length > 0)
        return releaseEntries(input.availableVersions, input.currentVersion, input.commits || []);
    return commitEntries(input.commits || [], input.installedCommitHash || "", !!input.offBranch);
}

// Merges and housekeeping commits are developer bookkeeping. They stay out of the
// release-level story unless the reader asks - except the version installed now,
// which is always how the list marks where the reader is.
function isInternal(item) {
    if (!item || item.isRelease || item.state === "current")
        return false;
    if (item.isMerge) {
        if (!item.children || item.children.length === 0)
            return true;
        for (var i = 0; i < item.children.length; i++) {
            if (internalTypes.indexOf(commitTypeName(item.children[i].subject)) < 0)
                return false;
        }
        return true;
    }
    return internalTypes.indexOf(item.type) >= 0;
}

function isCommitList(entries) {
    for (var i = 0; i < entries.length; i++) {
        if (!entries[i].isRelease && (entries[i].author || entries[i].subject))
            return true;
    }
    return false;
}

// The list a reader reads top to bottom: what is newer than their build, the line
// that says where their build sits, and what came before it. Collapsed, only the
// newest few of the newer ones show, so the answer fits above the fold.
function historyRows(entries, options) {
    var opts = options || {};
    var limit = opts.limit === undefined ? 5 : opts.limit;
    var expanded = !!opts.expanded;
    var showHousekeeping = !!opts.showHousekeeping;
    var installed = opts.installed || null;

    var newer = [];
    var older = [];
    var recent = [];
    var current = null;
    var housekeeping = 0;

    for (var i = 0; i < entries.length; i++) {
        var item = entries[i];
        if (item.state === "current") {
            current = item;
            continue;
        }
        var internal = isInternal(item);
        if (internal)
            housekeeping++;
        if (internal && !showHousekeeping)
            continue;
        if (opts.offBranch) {
            recent.push(item);
            continue;
        }
        if (item.state === "available")
            newer.push(item);
        else
            older.push(item);
    }

    if (opts.offBranch) {
        var shownRecent = expanded ? recent : recent.slice(0, limit);
        var recentRows = [];
        for (var r = 0; r < shownRecent.length; r++)
            recentRows.push(entryRow(shownRecent[r], false, false));
        return {
            rows: withDays(dedupeChildren(recentRows)),
            newerCount: 0,
            olderCount: 0,
            recentCount: recent.length,
            housekeepingCount: housekeeping,
            hiddenNewer: 0,
            hiddenOlder: 0,
            hiddenRecent: recent.length - shownRecent.length,
            hasCurrent: false,
            isCommitList: isCommitList(entries)
        };
    }

    var shownNewer = expanded ? newer : newer.slice(0, limit);
    var rows = [];
    for (var n = 0; n < shownNewer.length; n++)
        rows.push(entryRow(shownNewer[n], true, false));
    var divider = null;
    if (current !== null)
        divider = current;
    else if (installed !== null && newer.length > shownNewer.length)
        divider = installed;
    if (divider !== null) {
        rows.push({
            kind: "divider",
            label: divider.label || ""
        });
        if (current !== null)
            rows.push(entryRow(current, false, false));
    }
    if (expanded) {
        for (var o = 0; o < older.length; o++)
            rows.push(entryRow(older[o], false, true));
    }

    return {
        rows: withDays(dedupeChildren(rows)),
        newerCount: newer.length,
        olderCount: older.length,
        recentCount: 0,
        housekeepingCount: housekeeping,
        hiddenNewer: newer.length - shownNewer.length,
        hiddenOlder: expanded ? 0 : older.length,
        hiddenRecent: 0,
        hasCurrent: current !== null,
        isCommitList: isCommitList(entries)
    };
}

function entryRow(item, isNewer, isOlder) {
    return {
        kind: item.prNumber !== "" ? "pull" : "entry",
        entry: item,
        isNewer: isNewer,
        isOlder: isOlder,
        isHousekeeping: isInternal(item)
    };
}

function identityFromCommit(commit, fallbackShort) {
    var pr = prFromSubject(commit.subject);
    var subject = pr !== null && pr.title !== "" ? pr.title : (commit.isMerge ? mergeSubject(commit.subject) : strippedSubject(commit.subject));
    return {
        short: commit.hash || fallbackShort,
        fullHash: commit.fullHash || "",
        subject: subject,
        author: commit.author || "",
        dateMs: commit.dateMs || 0
    };
}

function installedIdentity(commits, installedFullHash) {
    if (!installedFullHash || !commits || commits.length === 0)
        return null;
    for (var i = 0; i < commits.length; i++) {
        var commit = commits[i];
        var full = commit.fullHash || "";
        var match = full !== "" && (full === installedFullHash || full.indexOf(installedFullHash) === 0);
        if (!match && commit.hash === installedFullHash)
            match = true;
        if (match)
            return identityFromCommit(commit, installedFullHash.substring(0, 7));
    }
    return null;
}

function newestIdentity(commits) {
    if (!commits)
        return null;
    for (var i = 0; i < commits.length; i++) {
        if (!commits[i].fullHash)
            continue;
        return identityFromCommit(commits[i], "");
    }
    return null;
}

var repositoryUrl = "https://github.com/caelestia-kde/caelestia";

function commitUrl(fullHash) {
    return fullHash ? repositoryUrl + "/commit/" + fullHash : "";
}

function compareUrl(fromFullHash, toFullHash) {
    if (!fromFullHash || !toFullHash)
        return "";
    return repositoryUrl + "/compare/" + fromFullHash + "..." + toFullHash;
}

// What the page previews: the entry the reader picked, otherwise the newest release
// the check found. Both the notes and their link come from here so they cannot
// describe different versions.
function previewEntry(entries, selectedId) {
    for (var i = 0; i < entries.length; i++) {
        if (entries[i].id === selectedId && entries[i].id !== "")
            return entries[i];
    }
    for (var a = 0; a < entries.length; a++) {
        if (entries[a].state === "available" && entries[a].isRelease)
            return entries[a];
    }
    return null;
}

function entryById(entries, id) {
    if (id === "")
        return null;
    for (var i = 0; i < entries.length; i++) {
        if (entries[i].id === id)
            return entries[i];
    }
    return null;
}

function formatNotes(body, maxLines) {
    var limit = maxLines === undefined ? 12 : maxLines;
    if (!body || body === "")
        return "";

    var lines = body.split("\n");
    var out = [];
    for (var i = 0; i < lines.length && out.length < limit; i++) {
        var line = lines[i].trim();
        if (line === "" || line.charAt(0) === "#")
            continue;
        line = line.replace(/\[([^\]]+)\]\([^)]*\)/g, "$1");
        line = line.replace(/^[*-]\s+/, "• ");
        out.push(line);
    }
    return out.join("\n");
}
