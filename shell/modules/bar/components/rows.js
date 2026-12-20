.pragma library

function indexOf(ids, id) {
    var list = ids || [];
    for (var i = 0; i < list.length; i++) {
        if (list[i] === id)
            return i;
    }
    return -1;
}

function plan(current, wanted) {
    var now = (current || []).slice();
    var want = wanted || [];
    var ops = [];

    var kept = {};
    for (var i = now.length - 1; i >= 0; i--) {
        var id = now[i];
        var keep = false;
        for (var k = 0; k < want.length; k++) {
            if (want[k].id === id) {
                keep = true;
                break;
            }
        }
        if (keep && !kept[id]) {
            kept[id] = true;
            continue;
        }
        ops.push({ op: "remove", index: i });
        now.splice(i, 1);
    }

    for (var w = 0; w < want.length; w++) {
        var entry = want[w];
        var at = indexOf(now, entry.id);
        if (at < 0) {
            ops.push({ op: "insert", index: now.length, entry: entry });
            now.push(entry.id);
            continue;
        }
        ops.push({ op: "set", index: at, entry: entry });
    }

    return ops;
}

function rankOf(ids, id) {
    var at = indexOf(ids, id);
    return at < 0 ? (ids || []).length : at;
}

function drawingOrder(rows, ids) {
    var list = rows || [];
    var ranked = [];
    for (var i = 0; i < list.length; i++)
        ranked.push({ at: i, rank: rankOf(ids, list[i].id) });
    ranked.sort(function (left, right) {
        return left.rank === right.rank ? left.at - right.at : left.rank - right.rank;
    });
    var order = [];
    for (var j = 0; j < ranked.length; j++)
        order.push(ranked[j].at);
    return order;
}

function ordered(items, ids, idOf) {
    var list = items || [];
    var order = drawingOrder(list.map(function (item) {
        return { id: idOf ? idOf(item) : item.id };
    }), ids);
    var sorted = [];
    for (var i = 0; i < order.length; i++)
        sorted.push(list[order[i]]);
    return sorted;
}

function takesPlace(row) {
    return !!row && row.visible !== false && row.length > 0;
}

function place(rows, ids, spacing) {
    var list = rows || [];
    var order = drawingOrder(list, ids);

    var count = 0;
    var breadth = 0;
    var along = 0;
    for (var i = 0; i < order.length; i++) {
        var row = list[order[i]];
        if (!takesPlace(row))
            continue;
        count++;
        breadth = Math.max(breadth, row.breadth);
        along += row.length + spacing;
    }

    var places = [];
    var at = 0;
    for (var j = 0; j < order.length; j++) {
        var other = list[order[j]];
        if (!takesPlace(other))
            continue;
        places.push({
            index: order[j],
            along: Math.round(at),
            cross: Math.max(0, Math.round((breadth - other.breadth) / 2))
        });
        at += other.length + spacing;
    }

    return {
        length: Math.max(0, along - (count > 0 ? spacing : 0)),
        breadth: breadth,
        places: places
    };
}
