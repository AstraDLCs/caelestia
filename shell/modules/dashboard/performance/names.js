.pragma library

function clean(name) {
    if (!name)
        return name;

    return name
        .replace(/\((R|TM)\)/gi, "")
        .replace(/\s+(w\/|with)\s+Radeon.*$/i, "")
        .replace(/\s*@\s*[\d.]+\s*GHz/i, "")
        .replace(/\b\d+-Core\b/i, "")
        .replace(/\b(Processor|CPU)\b/gi, "")
        .replace(/\s{2,}/g, " ")
        .trim();
}
