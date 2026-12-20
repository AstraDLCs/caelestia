.pragma library

var QUICK_TAP_WINDOW_MS = 250;

function gridLayout(count, width, height, gap, preferred, compact, requestedColumns, minimumWidth, minimumHeight = 0) {
    const aspect = compact ? 1 : 16 / 9;
    // Keep room for the title and window actions even when the list must scroll.
    const minimum = Math.max(minimumWidth, Math.ceil(minimumHeight * aspect), Math.min(preferred, compact ? 70 : 176));
    const capacity = Math.max(1, Math.floor(width / (minimum + gap)));
    const limit = Math.min(count, capacity, requestedColumns > 0 ? requestedColumns : count);
    let columns = limit;
    let tileWidth = minimum;

    // Grow the grid before shrinking previews. Among equally sized layouts,
    // prefer the shape closest to the available display.
    const target = Math.max(3, Math.ceil(Math.sqrt(count * width / height / aspect)));
    for (let n = requestedColumns > 0 ? limit : 1; n <= limit; ++n) {
        const rows = Math.ceil(count / n);
        const size = Math.min(Math.max(preferred, minimum), width / n - gap, (height / rows - gap) * aspect);
        if (size > tileWidth || (size === tileWidth && Math.abs(n - target) < Math.abs(columns - target))) {
            columns = n;
            tileWidth = size;
        }
    }

    tileWidth = Math.max(1, Math.floor(Math.min(tileWidth, width - gap, (height - gap) * aspect)));
    const cellWidth = tileWidth + gap;
    const cellHeight = tileWidth / aspect + gap;
    const rows = Math.min(Math.ceil(count / columns), Math.max(1, Math.floor(height / cellHeight)));
    return { columns, cellWidth, cellHeight, width: columns * cellWidth, height: Math.ceil(rows * cellHeight) };
}

function appKey(appId) {
    return (appId || "").trim().toLowerCase().replace(/\.desktop$/, "");
}

function modifiers(shortcut) {
    const keys = (shortcut || "").split(",")[0].split("+").slice(0, -1).map(key => key.trim().toLowerCase());
    const held = [];
    if (keys.some(key => key === "alt" || key === "option"))
        held.push("alt");
    if (keys.some(key => key === "ctrl" || key === "control"))
        held.push("ctrl");
    if (keys.some(key => key === "meta" || key === "super" || key === "win"))
        held.push("meta");
    // Shift reverses Alt+Tab. Shift still acts as a hold key on a Shift-only binding.
    if (!held.length && keys.includes("shift"))
        held.push("shift");
    return held;
}

function holdModifiers(shortcut, isPressed) {
    const alternatives = (shortcut || "").split(";").map(modifiers);
    return alternatives.find(held => held.length && held.every(isPressed)) ?? alternatives[0] ?? [];
}

function project(catalogue, options, context, query, workspaceAddresses) {
    const excluded = new Set((options.excludedApps || []).map(appKey).filter(Boolean));
    const words = query.trim().toLowerCase().split(/\s+/).filter(Boolean);
    const matches = catalogue.filter(window => {
        if (excluded.has(window.appKey) || excluded.has(appKey(window.appName)) || excluded.has(appKey(window.iconName)))
            return false;
        if ((!options.showMinimized && window.minimized) || (!options.showFullscreen && window.fullscreen))
            return false;
        if (workspaceAddresses && !workspaceAddresses.has(window.address))
            return false;
        if (!options.allScreens && context.output && window.monitor && window.monitor !== context.output)
            return false;
        if (context.scope === "currentApp" && (context.appKey ? context.appKey !== window.appKey : context.address !== window.address))
            return false;
        const text = [window.appName, window.class, window.title, window.desktopName].join(" ").toLowerCase();
        return words.every(word => text.includes(word));
    });

    const entries = [];
    const groups = new Map();
    for (const window of matches) {
        const key = context.scope === "applications" && window.appKey ? "app:" + window.appKey : "window:" + window.address;
        const group = groups.get(key);
        if (group) {
            group.windowCount++;
            group.active = group.active || window.address === context.address;
        } else {
            const entry = Object.assign({}, window, { key, windowCount: 1, active: window.address === context.address });
            groups.set(key, entry);
            entries.push(entry);
        }
    }

    // The catalogue is already most-recent-first. Qt's JS sort can reorder
    // equal entries, so preserve that order explicitly when other keys tie.
    if (!context.order && !options.minimizedLast && options.order === "recent")
        return entries;
    const recent = new Map(entries.map((entry, index) => [entry.key, index]));
    entries.sort((a, b) => {
        if (context.order) {
            const left = context.order.get(a.key) ?? Number.MAX_SAFE_INTEGER;
            const right = context.order.get(b.key) ?? Number.MAX_SAFE_INTEGER;
            if (left !== right)
                return left - right;
        }
        if (options.minimizedLast && a.minimized !== b.minimized)
            return a.minimized ? 1 : -1;
        const byRecency = recent.get(a.key) - recent.get(b.key);
        switch (options.order) {
        case "title":
            return (a.title || a.appName).localeCompare(b.title || b.appName) || byRecency;
        case "app":
            return a.appName.localeCompare(b.appName) || a.title.localeCompare(b.title) || byRecency;
        case "oldest":
            return a.firstSeen - b.firstSeen || byRecency;
        default:
            return byRecency;
        }
    });
    return entries;
}

function isQuickTap(releases, hold, now) {
    return hold.some(modifier => {
        const releasedAt = releases.get(modifier);
        return releasedAt !== undefined && now - releasedAt < QUICK_TAP_WINDOW_MS;
    });
}

function recentFirst(windows, active, previous) {
    const ordered = [];
    for (const address of [active, previous]) {
        const window = windows.find(candidate => candidate.address === address);
        if (window && !ordered.includes(window))
            ordered.push(window);
    }
    for (const window of windows) {
        if (!ordered.includes(window))
            ordered.push(window);
    }
    return ordered;
}

function anchored(windows, anchor) {
    return anchor ? recentFirst(windows, anchor.active, anchor.previous) : windows;
}

function pendingSwitchFor(from, to, pendingFocusAddress, windows) {
    if (!from || !to || from === to || pendingFocusAddress !== to)
        return null;
    if (!windows || !windows.some(window => window.address === to))
        return null;
    return { from, to };
}

function resolvePendingSwitch(pending, pendingFocusAddress, windows) {
    if (!pending || pendingFocusAddress !== pending.to)
        return null;
    const active = windows.find(window => window.address === pending.to);
    return active ? { active, previous: pending.from } : null;
}

function settledPrevious(pending, activeAddress) {
    return pending && activeAddress === pending.to ? pending.from : "";
}

function pendingAfterActiveChange(pending, activeAddress, pendingFocusAddress, windows) {
    if (!pending)
        return null;
    if (activeAddress === pending.to)
        return null;
    if (pendingFocusAddress !== pending.to)
        return null;
    if (!windows || !windows.some(window => window.address === pending.to))
        return null;
    return pending;
}

function indexAfter(entries, current, delta) {
    const count = entries.length;
    return count ? ((current + delta) % count + count) % count : -1;
}

function selectionAfter(entries, key, previousIndex) {
    const existing = entries.findIndex(entry => entry.key === key);
    if (existing >= 0)
        return existing;
    return entries.length ? Math.max(0, Math.min(previousIndex, entries.length - 1)) : -1;
}
