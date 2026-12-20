.pragma library

var OFF = "off";
var INTERVAL = "interval";
var UNTIL = "until";
var INDEFINITE = "indefinite";

var MODES = [OFF, INTERVAL, UNTIL, INDEFINITE];

function isMode(value) {
    return MODES.indexOf(value) !== -1;
}

function ends(mode) {
    return mode === INTERVAL || mode === UNTIL;
}

function restoredMode(stored, now) {
    const raw = stored && typeof stored === "object" ? stored : {};
    const mode = typeof raw.mode === "string" ? raw.mode : (raw.enabled === true ? INDEFINITE : OFF);
    if (!isMode(mode))
        return OFF;
    if (ends(mode) && !(Number(raw.until) > now))
        return OFF;
    return mode;
}

/// When the restored hold ends, or 0 when it has no end. Anything unreadable is treated as
/// "no end" so a corrupt number cannot invent one.
function restoredUntil(stored, mode) {
    if (!ends(mode))
        return 0;

    const until = Number(stored && stored.until);
    return isFinite(until) && until > 0 ? until : 0;
}

function restore(stored, now) {
    const mode = restoredMode(stored, now);
    const since = new Date((stored && stored.since) ?? now);
    return {
        mode: mode,
        since: isNaN(since.getTime()) ? new Date(now) : since,
        until: restoredUntil(stored, mode)
    };
}

function serialize(state) {
    return JSON.stringify({ mode: state.mode, since: state.since.toISOString(), until: state.until });
}
