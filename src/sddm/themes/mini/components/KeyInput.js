.pragma library

function isPrintable(text) {
    if (!text || text.length !== 1)
        return false;

    const code = text.charCodeAt(0);
    return code >= 0x20 && code !== 0x7f;
}

function firstInputText(text) {
    return isPrintable(text) ? text : "";
}
