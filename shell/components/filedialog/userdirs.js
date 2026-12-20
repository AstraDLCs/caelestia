.pragma library

function nameForPath(path, home, fallback) {
    let p = String(path ?? "");
    const h = String(home ?? "");
    if (p.endsWith("/"))
        p = p.slice(0, -1);
    if (!h || !p.startsWith(h + "/"))
        return fallback;
    return p.slice(h.length + 1) || fallback;
}
