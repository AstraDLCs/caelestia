.pragma library

var allowedBranches = ["main", "dev"];

function emptyCounts() {
    return {
        total: 0,
        features: 0,
        fixes: 0,
        other: 0
    };
}

function millis(iso) {
    var parsed = Date.parse(iso || "");
    return isNaN(parsed) ? 0 : parsed;
}

function tagsIn(decorations) {
    var tags = [];
    var pattern = /tag:\s*([^,)]+)/g;
    var match;
    while ((match = pattern.exec(decorations || "")) !== null)
        tags.push(match[1].trim());
    return tags;
}

function commitOf(fields) {
    var parents = (fields[6] || "").trim();
    return {
        hash: fields[2] || "",
        fullHash: fields[1] || "",
        subject: fields[3] || "",
        author: fields[4] || "",
        dateMs: millis(fields[5]),
        isMerge: parents === "" ? false : parents.split(/\s+/).length > 1,
        tags: tagsIn(fields[7]),
        files: [],
        fileCount: 0,
        children: [],
        childCount: 0
    };
}

function number(value) {
    var parsed = parseInt(value, 10);
    return isNaN(parsed) ? 0 : parsed;
}

function attach(state, line, last, byHash) {
    if (line.startsWith("PATH\t")) {
        if (last !== null)
            last.files.push(line.substring(5));
        return;
    }
    if (line.startsWith("MPATH\t")) {
        var mpath = line.split("\t");
        var merged = byHash.get(mpath[1]);
        if (merged !== undefined)
            merged.files.push(mpath[2] || "");
        return;
    }
    if (line.startsWith("MFILECOUNT\u001f")) {
        var mcount = line.split("\u001f");
        var counted = byHash.get(mcount[1]);
        if (counted !== undefined)
            counted.fileCount = number(mcount[2]);
        return;
    }
    if (line.startsWith("PRCOUNT\u001f")) {
        var pcount = line.split("\u001f");
        var pull = byHash.get(pcount[1]);
        if (pull !== undefined)
            pull.childCount = number(pcount[2]);
        return;
    }
    if (line.startsWith("PRCHILD\u001f")) {
        var child = line.split("\u001f");
        var owner = byHash.get(child[1]);
        if (owner !== undefined) {
            owner.children.push({
                hash: child[2] || "",
                subject: child[3] || "",
                author: child[4] || ""
            });
            if (owner.childCount < owner.children.length)
                owner.childCount = owner.children.length;
        }
    }
}

function note(state, line, last, byHash) {
    if (line.startsWith("FAIL|")) {
        state.error = line.substring(5).trim();
        return last;
    }
    if (line.startsWith("BRANCHES|")) {
        state.branches = line.substring(9).split(",").filter(b => b === "main" || b === "dev");
        if (state.branches.length === 0)
            state.branches = ["main"];
        return last;
    }
    if (line.startsWith("COMMIT\u001f") || line.startsWith("LOCAL_COMMIT\u001f")) {
        state.versionMode = false;
        var commit = commitOf(line.split("\u001f"));
        state.commits.push(commit);
        if (commit.fullHash !== "")
            byHash.set(commit.fullHash, commit);
        if (line.startsWith("COMMIT\u001f"))
            state.commitCount++;
        return commit;
    }
    if (line.startsWith("VERSION|")) {
        var version = line.split("|");
        state.versionMode = true;
        state.pendingCount = Math.max(1, number(version[3]));
        state.hasUpdate = true;
        return last;
    }
    if (line.startsWith("META|")) {
        var meta = line.split("|");
        state.currentVersion = meta[1] || "unknown";
        state.previousVersion = meta[3] || meta[2] || "unknown";
        state.versionMode = true;
        return last;
    }
    if (line.startsWith("RELEASE_JSON|") || line.startsWith("RELEASE_TAG|")) {
        var fromJson = line.startsWith("RELEASE_JSON|");
        var fields = fromJson ? null : line.split("|");
        var release = null;
        if (fromJson) {
            try {
                release = JSON.parse(line.slice("RELEASE_JSON|".length));
            } catch (_ignored) {
                return last;
            }
        }
        var tag = fromJson ? (release.tag || "") : (fields[1] || "");
        var published = fromJson ? (release.published || "") : (fields[2] || "");
        state.versionMode = true;
        if (tag === "")
            return last;
        var when = millis(published);
        if (when > state.latestMs)
            state.latestMs = when;
        state.commits.push({
            hash: "",
            fullHash: "",
            subject: tag,
            author: "",
            dateMs: when,
            isMerge: false,
            tags: [],
            files: [],
            fileCount: 0,
            children: [],
            childCount: 0,
            details: fromJson ? (release.body || "") : ""
        });
        state.versions.push(tag);
        return last;
    }
    if (line.startsWith("AHEAD|")) {
        state.versionMode = false;
        state.pendingCount = number(line.substring(6).trim());
        state.hasUpdate = state.pendingCount > 0;
        return last;
    }
    if (line.startsWith("MORE|")) {
        state.hasMore = line.substring(5).trim() === "1";
        return last;
    }
    if (line.startsWith("SINCE|")) {
        var since = line.split("|");
        state.sinceTag = since[1] || "";
        state.sinceCount = number(since[2]);
        return last;
    }
    if (line.startsWith("DIGEST|")) {
        var digest = line.split("|");
        state.rangeCounts = {
            total: number(digest[1]),
            features: number(digest[2]),
            fixes: number(digest[3]),
            other: number(digest[4])
        };
        return last;
    }
    if (line.startsWith("LOCAL|")) {
        state.installedHash = line.substring(6).trim();
        return last;
    }
    return last;
}

function settled(state, byHash) {
    if (!state.versionMode && state.installedHash === "") {
        state.pendingCount = 0;
        state.hasUpdate = false;
    }
    if (state.versionMode) {
        state.installedHash = "";
        state.sinceTag = "";
        state.sinceCount = 0;
        state.rangeCounts = emptyCounts();
        state.hasMore = false;
        state.commitCount = 0;
    }

    var seen = new Map();
    var commits = [];
    for (var i = 0; i < state.commits.length; i++) {
        var commit = state.commits[i];
        var key = commit.fullHash || `${commit.hash}|${commit.subject}`;
        var previous = seen.get(key);
        if (previous === undefined) {
            seen.set(key, commit);
            commits.push(commit);
        } else if (!previous.details && commit.details) {
            commits[commits.indexOf(previous)] = commit;
            seen.set(key, commit);
        }
    }
    state.commits = commits;

    if (!state.versionMode && state.installedHash !== "") {
        var found = false;
        for (var c = 0; c < commits.length; c++) {
            if (commits[c].fullHash === state.installedHash) {
                found = true;
                break;
            }
        }
        state.localOffBranch = !found;
    }

    var versions = [];
    var known = {};
    for (var v = 0; v < state.versions.length; v++) {
        if (known[state.versions[v]])
            continue;
        known[state.versions[v]] = true;
        versions.push(state.versions[v]);
    }
    state.versions = state.versionMode ? versions : [];
    if (state.versionMode && state.previousVersion === "unknown" && state.versions.length > 1)
        state.previousVersion = state.versions[1];
    if (!state.versionMode)
        state.latestMs = 0;
    return state;
}

function parse(text) {
    var state = {
        error: "",
        branches: allowedBranches.slice(),
        versionMode: false,
        currentVersion: "unknown",
        previousVersion: "unknown",
        pendingCount: 0,
        hasUpdate: false,
        commits: [],
        versions: [],
        installedHash: "",
        sinceTag: "",
        sinceCount: 0,
        rangeCounts: emptyCounts(),
        hasMore: false,
        commitCount: 0,
        latestMs: 0,
        localOffBranch: false
    };
    var byHash = new Map();
    var last = null;
    var lines = String(text || "").trim().split("\n");
    for (var i = 0; i < lines.length; i++) {
        var line = lines[i].trim();
        if (line === "")
            continue;
        if (line.startsWith("PATH\t") || line.startsWith("MPATH\t") || line.startsWith("MFILECOUNT\u001f")
            || line.startsWith("PRCOUNT\u001f") || line.startsWith("PRCHILD\u001f"))
            attach(state, line, last, byHash);
        else
            last = note(state, line, last, byHash);
    }
    return settled(state, byHash);
}

function parseMore(text) {
    var state = {
        error: "",
        commits: [],
        hasMore: false,
        commitCount: 0
    };
    var byHash = new Map();
    var last = null;
    var lines = String(text || "").trim().split("\n");
    for (var i = 0; i < lines.length; i++) {
        var line = lines[i].trim();
        if (line === "")
            continue;
        if (line.startsWith("COMMIT\u001f") || line.startsWith("LOCAL_COMMIT\u001f")) {
            var commit = commitOf(line.split("\u001f"));
            state.commits.push(commit);
            if (commit.fullHash !== "")
                byHash.set(commit.fullHash, commit);
            state.commitCount++;
            last = commit;
        } else if (line.startsWith("MORE|")) {
            state.hasMore = line.substring(5).trim() === "1";
        } else if (line.startsWith("FAIL|")) {
            state.error = line.substring(5).trim();
        } else if (line.startsWith("PATH\t") || line.startsWith("MPATH\t") || line.startsWith("MFILECOUNT\u001f")
            || line.startsWith("PRCOUNT\u001f") || line.startsWith("PRCHILD\u001f")) {
            attach(state, line, last, byHash);
        }
    }
    return state;
}
