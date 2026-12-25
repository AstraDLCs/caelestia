.pragma library

function maxScroll(contentSpan, computedSpan, viewSpan) {
    const fullSpan = Math.max(contentSpan, computedSpan);
    return Math.max(0, fullSpan - viewSpan);
}

function primaryDelta(delta, isHorizontal) {
    return isHorizontal
        ? (Math.abs(delta.x) > Math.abs(delta.y) ? delta.x : delta.y)
        : (Math.abs(delta.y) > Math.abs(delta.x) ? delta.y : delta.x);
}

function clampScroll(value, limit) {
    return Math.max(0, Math.min(limit, value));
}

function pixelScrollTarget(current, rawPixel, limit) {
    return clampScroll(current - rawPixel, limit);
}

function wheelScrollTarget(current, rawDelta, step, limit) {
    return clampScroll(current - (rawDelta / 120) * step, limit);
}

function minimizeRect(index, layout) {
    const size = Math.round(layout.itemSize);
    const step = layout.itemSize + layout.spacing;
    const offset = Math.max(0, Math.min(index * step - layout.scrolled, layout.span - size));

    let x = Math.round(layout.isHorizontal ? layout.originX + offset : layout.originX);
    let y = Math.round(layout.isHorizontal ? layout.originY : layout.originY + offset);
    let w = size;
    let h = size;

    if (layout.edgeAnchor) {
        if (layout.position === "left" || layout.position === "right") {
            x = 0;
            w = 1;
        } else {
            y = 0;
            h = 1;
        }
    } else if (layout.position === "left") {
        w = x + size;
        x = 0;
    } else if (layout.position === "right") {
        w = layout.winWidth > 0 ? layout.winWidth - x : size;
    } else if (layout.position === "top") {
        h = y + size;
        y = 0;
    } else if (layout.position === "bottom") {
        h = layout.winHeight > 0 ? layout.winHeight - y : size;
    }

    return { x: x, y: y, w: w, h: h };
}
