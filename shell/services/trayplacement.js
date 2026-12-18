.pragma library

var OFF = "off";
var TRAY = "tray";
var BAR = "bar";

var TRAY_ZONE = "tray";
var BAR_ZONE = "right";

function rowOf(rows, id) {
    var list = rows || [];
    for (var i = 0; i < list.length; i++) {
        if (list[i].id === id)
            return list[i];
    }
    return null;
}

function placeOf(row, fallback) {
    if (!row)
        return fallback;
    if (row.enabled === false)
        return OFF;
    return row.zone === TRAY_ZONE ? TRAY : BAR;
}

function trayFallback(state, compact) {
    if (state === "hidden")
        return OFF;
    if (state === "visible")
        return BAR;
    return compact ? TRAY : BAR;
}

function statusPlace(enabled, row, fallback) {
    return enabled ? placeOf(row, fallback) : OFF;
}

function sameRows(a, b) {
    var left = a || [];
    var right = b || [];
    if (left.length !== right.length)
        return false;
    for (var i = 0; i < left.length; i++) {
        if (left[i].id !== right[i].id || left[i].enabled !== right[i].enabled || left[i].zone !== right[i].zone || Boolean(left[i].inStatusPill) !== Boolean(right[i].inStatusPill))
            return false;
    }
    return true;
}

// The tray's order is the one list both the bar and the box read. An icon
// dragged onto the bar also keeps its own row there, so stepping it from
// settings has to move that row too, without disturbing the widgets sharing
// the slots it uses.
function arrangeTrayRows(rows, prefix, order) {
    var list = rows || [];
    var rank = {};
    var keys = order || [];
    for (var i = 0; i < keys.length; i++)
        rank[keys[i]] = i;

    var slots = [];
    var trayRows = [];
    for (var j = 0; j < list.length; j++) {
        var row = list[j];
        var id = row.id || "";
        if (!id.startsWith(prefix) || row.enabled === false || (row.zone || "") === TRAY_ZONE)
            continue;
        slots.push(j);
        trayRows.push(row);
    }
    if (trayRows.length < 2)
        return list;

    var sorted = trayRows.slice().sort(function (a, b) {
        var ar = rank[a.id.substring(prefix.length)];
        var br = rank[b.id.substring(prefix.length)];
        if (ar === undefined)
            ar = Number.MAX_SAFE_INTEGER;
        if (br === undefined)
            br = Number.MAX_SAFE_INTEGER;
        return ar - br;
    });
    var changed = false;
    for (var k = 0; k < sorted.length; k++) {
        if (sorted[k] !== trayRows[k])
            changed = true;
    }
    if (!changed)
        return list;

    var next = list.slice();
    for (var slot = 0; slot < slots.length; slot++)
        next[slots[slot]] = sorted[slot];
    return next;
}

function declaredIndex(widgets, id) {
    var list = widgets || [];
    for (var i = 0; i < list.length; i++) {
        if (list[i].id === id)
            return i;
    }
    return -1;
}

function insertIndex(rows, id, widgets, anchorId) {
    var list = rows || [];
    var target = declaredIndex(widgets, id);
    if (target >= 0) {
        for (var i = list.length - 1; i >= 0; i--) {
            var other = declaredIndex(widgets, list[i].id);
            if (other >= 0 && other < target)
                return i + 1;
        }
        return 0;
    }
    if (anchorId) {
        for (var j = 0; j < list.length; j++) {
            if (list[j].id === anchorId)
                return j;
        }
    }
    return list.length;
}

function withRow(rows, id, row, widgets, anchorId) {
    var next = (rows || []).slice();
    for (var i = 0; i < next.length; i++) {
        if (next[i].id === id) {
            next[i] = row;
            return next;
        }
    }
    next.splice(insertIndex(next, id, widgets, anchorId), 0, row);
    return next;
}

function withoutRow(rows, id) {
    var list = rows || [];
    for (var i = 0; i < list.length; i++) {
        if (list[i].id === id)
            return list.slice(0, i).concat(list.slice(i + 1));
    }
    return list;
}

function movedBefore(rows, id, beforeId, widgets, zones, anchorOf) {
    if (!beforeId || id === beforeId)
        return rows || [];
    var ensure = function (list, entryId) {
        if (rowOf(list, entryId))
            return list;
        var declared = (zones || {})[entryId] || BAR_ZONE;
        return withRow(list, entryId, {
            id: entryId,
            enabled: true,
            zone: declared
        }, widgets, anchorOf(entryId));
    };

    var next = ensure(ensure(rows || [], id), beforeId);
    var at = indexOfRow(next, id);
    var moving = next[at];
    var rest = next.slice(0, at).concat(next.slice(at + 1));
    var target = indexOfRow(rest, beforeId);
    return rest.slice(0, target).concat([moving], rest.slice(target));
}

function dropIndex(slot, carriedAt) {
    if (carriedAt >= 0 && carriedAt < slot)
        return slot - 1;
    return slot;
}

function indexOfRow(rows, id) {
    var list = rows || [];
    for (var i = 0; i < list.length; i++) {
        if (list[i].id === id)
            return i;
    }
    return list.length;
}

function plan(request) {
    var rows = request.rows || [];
    var id = request.id;
    var place = request.place;
    var beforeId = request.beforeId || "";
    var zone = request.zone;
    var declaredZone = request.declaredZone || BAR_ZONE;
    var row = rowOf(rows, id);
    var widgets = request.widgets;
    var zones = request.zones;
    var anchorOf = request.anchorOf || function () {
        return "";
    };

    if (request.kind === "trayItem") {
        if (place === TRAY) {
            var inBox = withRow(rows, id, {
                id: id,
                enabled: true,
                zone: TRAY_ZONE
            }, widgets, anchorOf(id));
            return {
                rows: beforeId ? movedBefore(inBox, id, beforeId, widgets, zones, anchorOf) : inBox,
                trayState: "collapsed",
                trayKey: request.trayKey
            };
        }
        if (place === OFF)
            return {
                rows: withRow(rows, id, {
                    id: id,
                    enabled: false,
                    zone: row ? (row.zone || declaredZone) : declaredZone
                }, widgets, anchorOf(id)),
                trayState: "hidden",
                trayKey: request.trayKey
            };
        if (!beforeId && zone === undefined)
            return {
                rows: row ? withRow(rows, id, {
                    id: id,
                    enabled: true,
                    zone: row.zone || declaredZone
                }, widgets, anchorOf(id)) : withoutRow(rows, id),
                trayState: "visible",
                trayKey: request.trayKey
            };
        var onBar = withRow(rows, id, {
            id: id,
            enabled: true,
            zone: zone || BAR_ZONE
        }, widgets, anchorOf(id));
        return {
            rows: beforeId ? movedBefore(onBar, id, beforeId, widgets, zones, anchorOf) : onBar,
            trayState: "visible",
            trayKey: request.trayKey
        };
    }

    if (place === TRAY) {
        var boxed = withRow(rows, id, {
            id: id,
            enabled: true,
            zone: TRAY_ZONE
        }, widgets, anchorOf(id));
        return {
            rows: beforeId ? movedBefore(boxed, id, beforeId, widgets, zones, anchorOf) : boxed,
            iconEnabled: request.kind === "statusIcon" ? true : null
        };
    }

    if (request.kind === "statusIcon") {
        if (place === OFF) {
            var offRow = {
                id: id,
                enabled: false,
                zone: row ? (row.zone || declaredZone) : declaredZone
            };
            if (row && row.inStatusPill !== undefined)
                offRow.inStatusPill = row.inStatusPill;
            return {
                rows: row ? withRow(rows, id, offRow, widgets, anchorOf(id)) : rows,
                iconEnabled: false
            };
        }
        var switchedOn = row ? withRow(rows, id, {
            id: id,
            enabled: true,
            zone: row.zone || declaredZone
        }, widgets, anchorOf(id)) : rows;
        if (beforeId) {
            var nextRow = {
                id: id,
                enabled: true,
                zone: zone || BAR_ZONE
            };
            if (request.inStatusPill !== undefined)
                nextRow.inStatusPill = request.inStatusPill;
            else if (row && row.inStatusPill !== undefined)
                nextRow.inStatusPill = row.inStatusPill;
            return {
                rows: movedBefore(withRow(switchedOn, id, nextRow, widgets, anchorOf(id)), id, beforeId, widgets, zones, anchorOf),
                iconEnabled: true
            };
        }
        if (zone === undefined)
            return {
                rows: switchedOn,
                iconEnabled: true
            };
        if (zone === declaredZone && request.inStatusPill === undefined)
            return {
                rows: withoutRow(switchedOn, id),
                iconEnabled: true
            };
        var placedStatusRow = {
            id: id,
            enabled: true,
            zone: zone
        };
        if (request.inStatusPill !== undefined)
            placedStatusRow.inStatusPill = request.inStatusPill;
        return {
            rows: withRow(switchedOn, id, placedStatusRow, widgets, anchorOf(id)),
            iconEnabled: true
        };
    }

    if (place === OFF)
        return {
            rows: withRow(rows, id, {
                id: id,
                enabled: false,
                zone: row ? (row.zone || declaredZone) : declaredZone
            }, widgets, anchorOf(id))
        };
    var widgetRow = {
        id: id,
        enabled: true,
        zone: zone || (beforeId ? BAR_ZONE : (row ? (row.zone || declaredZone) : declaredZone))
    };
    if (request.inStatusPill !== undefined)
        widgetRow.inStatusPill = request.inStatusPill;
    else if (row && row.inStatusPill !== undefined)
        widgetRow.inStatusPill = row.inStatusPill;
    var placed = withRow(rows, id, widgetRow, widgets, anchorOf(id));
    return {
        rows: beforeId ? movedBefore(placed, id, beforeId, widgets, zones, anchorOf) : placed
    };
}
