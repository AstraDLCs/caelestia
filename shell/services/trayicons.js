.pragma library

function pidOf(id) {
    const match = /^(\d+)-\d+$/.exec(id);
    return match ? match[1] : "";
}

function isGenericId(id) {
    return /^chrome_status_icon_\d+$/.test(String(id ?? ""));
}

function commOfLabel(label, comms) {
    const normalize = value => String(value ?? "").toLowerCase().replace(/[^a-z0-9]+/g, " ").trim();
    const needle = normalize(label);
    if (needle.length < 2)
        return "";
    let best = "";
    let bestScore = 0;
    for (const comm of comms ?? []) {
        const candidate = normalize(comm);
        if (candidate.length < 2)
            continue;
        const exact = candidate === needle;
        const words = needle.split(" ");
        const token = words.includes(candidate) || words.join("") === candidate.replace(/ /g, "");
        if (!exact && !token)
            continue;
        const score = exact ? 1000 : candidate.length;
        if (score > bestScore) {
            best = comm;
            bestScore = score;
        }
    }
    return best;
}

function themeIconName(icon) {
    if (!icon || !icon.startsWith("image://icon/"))
        return "";
    const name = icon.slice("image://icon/".length);
    return name && !name.includes("/") ? name : "";
}

function prettify(name) {
    return String(name ?? "").replace(/[_-]+/g, " ").replace(/\s+/g, " ").trim();
}

// `comm` is the process behind the notifier, when it is known. Both forms name the
// app rather than the process hosting it, which is what changes between launches.
function keyOf(id, icon, comm) {
    if (comm)
        return `proc:${comm}`;
    const name = themeIconName(icon);
    return name ? `icon:${name}` : id;
}

function labelOf(key) {
    const value = String(key ?? "");
    return /^(proc|icon):/.test(value) ? prettify(value.replace(/^(proc|icon):/, "")) : value;
}

function iconNameOf(key) {
    return String(key ?? "").replace(/^(proc|icon):/, "");
}

function readableTitle(title) {
    const value = String(title ?? "").trim();
    if (value.length === 0)
        return "";
    if (/^\d+-\d+$/.test(value) || value.startsWith("org.kde.StatusNotifierItem") || isGenericId(value))
        return "";
    return value;
}

function stateOf(key, hidden, visible) {
    if (hidden.includes(key))
        return "hidden";
    if (visible.includes(key))
        return "visible";
    return "collapsed";
}

function sameList(a, b) {
    const left = a ?? [];
    const right = b ?? [];
    if (left.length !== right.length)
        return false;
    for (let i = 0; i < left.length; i++) {
        if (left[i] !== right[i])
            return false;
    }
    return true;
}

function ordered(rows, order) {
    if (order.length === 0)
        return rows;
    const rank = key => {
        const index = order.indexOf(key);
        return index < 0 ? order.length : index;
    };
    return rows.map((row, index) => ({
            row,
            index
        })).sort((a, b) => rank(a.row.key) - rank(b.row.key) || a.index - b.index).map(entry => entry.row);
}
