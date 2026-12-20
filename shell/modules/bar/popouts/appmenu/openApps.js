.pragma library

function preferPrimary(candidate, current) {
    if (!current)
        return true;
    const candidateFocused = Boolean(candidate.focused);
    const currentFocused = Boolean(current.focused);
    if (candidateFocused !== currentFocused)
        return candidateFocused;
    return String(candidate.address ?? "") < String(current.address ?? "");
}

function build(windows, describe, activeKey) {
    const groups = new Map();
    const active = String(activeKey ?? "").toLowerCase();

    for (const window of windows || []) {
        const appClass = String(window?.class ?? "");
        if (!appClass || appClass.toLowerCase().includes("xwaylandvideobridge"))
            continue;

        const info = describe(appClass, window) || {};
        const key = String(info.key || appClass).toLowerCase();
        let group = groups.get(key);
        if (!group) {
            group = {
                key: key,
                name: info.name || appClass,
                iconSource: info.iconSource || "",
                entry: info.entry ?? null,
                primary: null,
                primaryAddress: "",
                count: 0,
                isCurrent: active !== "" && key === active
            };
            groups.set(key, group);
        }

        group.count += 1;
        if (!group.iconSource && info.iconSource)
            group.iconSource = info.iconSource;
        if (preferPrimary(window, group.primary)) {
            group.primary = window;
            group.primaryAddress = String(window.address ?? "");
            if (info.iconSource)
                group.iconSource = info.iconSource;
        }
    }

    return Array.from(groups.values())
        .map(group => ({
            key: group.key,
            name: group.name,
            iconSource: group.iconSource,
            entry: group.entry,
            primaryAddress: group.primaryAddress,
            count: group.count,
            isCurrent: group.isCurrent
        }))
        .sort((a, b) => a.name.toLowerCase().localeCompare(b.name.toLowerCase()) || a.key.localeCompare(b.key));
}
