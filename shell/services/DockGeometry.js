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

function minimizeRect(input) {
    const size = Math.round(input.itemSize);
    const step = input.itemSize + input.spacing;
    const offset = Math.max(0, Math.min(input.index * step - input.scrolled, input.span - size));

    let x = Math.round(input.isHorizontal ? input.originX + offset : input.originX);
    let y = Math.round(input.isHorizontal ? input.originY : input.originY + offset);
    let w = size;
    let h = size;

    if (input.edgeAnchor) {
        if (input.position === "left" || input.position === "right") {
            x = 0;
            w = 1;
        } else {
            y = 0;
            h = 1;
        }
    } else if (input.position === "left") {
        w = x + size;
        x = 0;
    } else if (input.position === "right") {
        w = input.winWidth > 0 ? input.winWidth - x : size;
    } else if (input.position === "top") {
        h = y + size;
        y = 0;
    } else if (input.position === "bottom") {
        h = input.winHeight > 0 ? input.winHeight - y : size;
    }

    return { x: x, y: y, w: w, h: h };
}
