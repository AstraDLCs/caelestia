.pragma library

function activeScreen(names, cursor, focused, fallback) {
    const list = names || [];
    if (cursor && list.indexOf(cursor) !== -1)
        return cursor;
    if (focused && list.indexOf(focused) !== -1)
        return focused;
    if (fallback)
        return fallback;
    return list.length > 0 ? list[0] : "";
}

function tileAtIndex(tiles, index) {
    if (!tiles || index < 0 || index >= tiles.length)
        return null;
    return tiles[index];
}

function reorderSnapshot(tiles) {
    return tiles ? tiles.slice() : null;
}

function reorderMove(tiles, from, to) {
    if (!tiles)
        return null;
    if (from === undefined || to === undefined || from === to)
        return null;
    if (from < 0 || to < 0 || from >= tiles.length || to >= tiles.length)
        return null;
    const next = tiles.slice();
    next.splice(to, 0, next.splice(from, 1)[0]);
    return next;
}

function pinnedIds(tiles) {
    return (tiles || []).filter(t => t.isPinned).map(t => t.id);
}

function orderChanged(current, next) {
    const a = current || [];
    const b = next || [];
    if (a.length !== b.length)
        return true;
    for (let i = 0; i < a.length; i++) {
        if (a[i] !== b[i])
            return true;
    }
    return false;
}

function matchesApp(pattern, id, testRegex) {
    if (!pattern || !id)
        return false;
    if (pattern === id)
        return true;
    if (testRegex(pattern, id))
        return true;
    if (id.endsWith(".desktop") && testRegex(pattern, id.replace(".desktop", "")))
        return true;
    if (pattern.endsWith(".desktop") && testRegex(id, pattern.replace(".desktop", "")))
        return true;
    return false;
}

function isPinned(pinned, id, matches) {
    if (!id)
        return false;
    const current = pinned || [];
    for (let i = 0; i < current.length; i++) {
        if (matches(current[i], id))
            return true;
    }
    return false;
}

function pin(pinned, id, matches) {
    if (!id)
        return (pinned || []).slice();
    const next = (pinned || []).slice();
    if (!isPinned(next, id, matches))
        next.push(id);
    return next;
}

function unpin(pinned, id, matches) {
    return (pinned || []).filter(item => !matches(item, id));
}

function trackLaunch(launching, timestamps, key, now) {
    const nextLaunching = Object.assign({}, launching);
    const nextTimestamps = Object.assign({}, timestamps);
    nextLaunching[key] = true;
    nextTimestamps[key] = now;
    return { launching: nextLaunching, timestamps: nextTimestamps };
}

function expireLaunching(launching, timestamps, now, ttl) {
    const nextLaunching = Object.assign({}, launching);
    const nextTimestamps = Object.assign({}, timestamps);
    let changed = false;
    for (const key of Object.keys(nextLaunching)) {
        if (nextTimestamps[key] && now - nextTimestamps[key] > ttl) {
            delete nextLaunching[key];
            delete nextTimestamps[key];
            changed = true;
        }
    }
    return { launching: nextLaunching, timestamps: nextTimestamps, changed: changed };
}
