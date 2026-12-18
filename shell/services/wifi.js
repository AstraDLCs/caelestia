.pragma library

/// Signal level in dBm for `interfaceName` from `/proc/net/wireless`, or null when
/// there is no usable reading. Layout after the colon: status, link quality, level,
/// noise, then counters.
function levelOf(procText, interfaceName) {
    const iface = String(interfaceName ?? "").trim();
    if (!iface)
        return null;

    for (const raw of String(procText ?? "").split("\n")) {
        const fields = raw.trim().split(/\s+/);
        if (fields.length < 4 || fields[0] !== iface + ":")
            continue;

        const level = Number(fields[3]);
        if (!isFinite(level) || level >= 0 || level <= -255)
            return null;
        return level;
    }
    return null;
}

function qualityOf(dbm) {
    const value = Number(dbm);
    if (dbm === null || dbm === undefined || !isFinite(value))
        return null;

    return Math.max(0, Math.min(100, Math.round(2 * (value + 100))));
}

/// The whole reading in one step: the link's quality, or -1 when there was nothing to
/// read. One number and one "unknown", rather than a null a caller has to remember to
/// handle before it becomes a zero that looks like a dead link.
function qualityFromProc(procText, interfaceName) {
    const quality = qualityOf(levelOf(procText, interfaceName));
    return quality === null ? -1 : quality;
}
