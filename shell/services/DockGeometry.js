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

function clampValue(value, limit) {
    return Math.max(0, Math.min(limit, value));
}

function pixelScrollTarget(current, rawPixel, limit) {
    return clampValue(current - rawPixel, limit);
}

function wheelScrollTarget(current, rawDelta, step, limit) {
    return clampValue(current - (rawDelta / 120) * step, limit);
}

function scrollLimit(listView, isHorizontal, contentSpan) {
    return maxScroll(
        isHorizontal ? listView.contentWidth : listView.contentHeight,
        contentSpan,
        isHorizontal ? listView.width : listView.height);
}

function clampScroll(listView, isHorizontal, contentSpan) {
    const limit = scrollLimit(listView, isHorizontal, contentSpan);
    if (isHorizontal) {
        if (listView.contentX > limit)
            listView.contentX = limit;
    } else if (listView.contentY > limit) {
        listView.contentY = limit;
    }
}

// Returns true when the view jumped synchronously and the caller must republish
// its geometry; animated wheel scrolling republishes when the animation stops.
function scrollByWheel(listView, scrollAnim, isHorizontal, contentSpan, step, angleDelta, pixelDelta) {
    const limit = scrollLimit(listView, isHorizontal, contentSpan);
    if (limit <= 0)
        return false;

    const rawPixel = primaryDelta(pixelDelta, isHorizontal);
    if (rawPixel !== 0) {
        scrollAnim.stop();
        const current = isHorizontal ? listView.contentX : listView.contentY;
        const target = pixelScrollTarget(current, rawPixel, limit);
        if (isHorizontal)
            listView.contentX = target;
        else
            listView.contentY = target;
        return true;
    }

    const rawDelta = primaryDelta(angleDelta, isHorizontal);
    if (rawDelta === 0)
        return false;

    const current = scrollAnim.running ? scrollAnim.to : (isHorizontal ? listView.contentX : listView.contentY);
    const target = wheelScrollTarget(current, rawDelta, step, limit);

    scrollAnim.stop();
    scrollAnim.from = isHorizontal ? listView.contentX : listView.contentY;
    scrollAnim.to = target;
    scrollAnim.start();
    return false;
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
