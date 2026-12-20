.pragma library

/// Null or missing rows/matches are safely skipped: a null array element would
/// crash `row?.name` in plain JavaScript engines, and a missing `name`/`text`
/// property must not pollute the dedup Set with the string "undefined".
function mergeResults(apps, krunner) {
    const rows = Array.from(apps ?? []).filter(row => row != null);
    const seen = new Set();

    function labelOf(row, property) {
        const value = row?.[property];
        return value != null ? String(value).trim().toLowerCase() : "";
    }

    for (const row of rows) {
        const label = labelOf(row, "name");
        if (label)
            seen.add(label);
    }

    for (const match of Array.from(krunner ?? []).filter(m => m != null)) {
        const label = labelOf(match, "text");
        if (!label || seen.has(label))
            continue;
        seen.add(label);
        rows.push(match);
    }

    return rows;
}
