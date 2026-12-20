.pragma library

// Lookup candidates for the sender of a notification. Paths and URLs are skipped
// because they come from icons or attachments, not application identities.
function candidates(desktopEntry, desktopHint, appIcon, appName) {
    var names = [];

    function push(value) {
        var text = String(value ?? "").trim();
        if (text.length < 2 || text.includes("/") || text.startsWith("file:"))
            return;

        var variants = [text, text.replace(/\s+/g, "-"), text.replace(/\s+/g, "."), text.replace(/\s+/g, "")];
        for (var i = 0; i < variants.length; ++i) {
            var lowered = variants[i].toLowerCase();
            if (lowered.length >= 2 && !names.includes(lowered))
                names.push(lowered);
        }
    }

    push(desktopEntry);
    push(desktopHint);
    push(appIcon);
    push(appName);
    return names;
}

function entryMatches(entry, names, classNamesApp) {
    var identities = [entry.id, entry.startupClass ?? "", entry.name ?? ""];
    for (var i = 0; i < identities.length; ++i) {
        var identity = identities[i];
        if (!identity)
            continue;
        for (var j = 0; j < names.length; ++j) {
            if (classNamesApp(identity, [names[j]]))
                return true;
        }
    }
    return false;
}

function findEntry(names, heuristicLookup, applications, classNamesApp) {
    for (var i = 0; i < names.length; ++i) {
        var found = heuristicLookup(names[i]);
        if (found)
            return found;
    }
    for (var j = 0; j < applications.length; ++j) {
        var entry = applications[j];
        if (entry && entryMatches(entry, names, classNamesApp))
            return entry;
    }
    return null;
}

function matchingWindows(windows, names, entry, classNamesApp) {
    var all = names.slice();
    if (entry)
        all.push(entry.id ?? "", entry.startupClass ?? "", entry.name ?? "");
    if (!windows || all.length === 0)
        return [];
    return windows.filter(function (w) {
        return w && classNamesApp(w.class ?? "", all);
    });
}

function chooseWindow(windows, activeAddress) {
    if (!windows || windows.length === 0)
        return null;

    var active = String(activeAddress ?? "");
    return windows.find(function (w) {
        return !w.minimized && (w.focused || String(w.address ?? "") === active);
    }) ?? windows.find(function (w) {
        return !w.minimized;
    }) ?? windows[0];
}

var BLOCKED_APPS = ["notify-send", "screenshot", "color picker"];

function isBlockedSender(appName, desktopEntry) {
    var lower = String(appName ?? "").toLowerCase();
    if (lower.startsWith("caelestia") || BLOCKED_APPS.indexOf(lower) !== -1)
        return true;
    return String(desktopEntry ?? "").toLowerCase().startsWith("caelestia");
}

function isBlockedEntry(entry) {
    return !entry || String(entry.id ?? "").includes("caelestia-shell");
}

function primaryAction(actions) {
    var list = actions ?? [];
    return list.find(function (a) {
        return a.identifier === "default";
    }) ?? list.find(function (a) {
        return a.identifier === "open";
    }) ?? list.find(function (a) {
        return a.identifier === "run";
    }) ?? (list.length === 1 ? list[0] : null);
}

function opensApp(action) {
    if (!action)
        return false;
    return action.identifier === "default" || action.identifier === "open" || action.identifier === "run";
}
