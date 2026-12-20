.pragma library

// The closed vocabulary a plugin manifest may draw from. A manifest that declares something
// outside this list is not refused - it is loaded with that capability withheld and told so,
// because a plugin written for a newer shell should still work for what this one understands.
var all = [
    {
        id: "process",
        label: "Commands",
        detail: "Runs commands and opens applications."
    },
    {
        id: "files:read",
        label: "Reads files",
        detail: "Reads files outside its own folder."
    },
    {
        id: "files:write",
        label: "Writes files",
        detail: "Writes files outside its own folder."
    },
    {
        id: "network",
        label: "Network",
        detail: "Sends and receives data over the network."
    },
    {
        id: "session",
        label: "Session",
        detail: "Can lock, log out, suspend, or restart."
    },
    {
        id: "clipboard",
        label: "Clipboard",
        detail: "Reads what you copy, and writes to it."
    },
    {
        id: "notify",
        label: "Notifications",
        detail: "Posts notifications."
    },
    {
        id: "theme",
        label: "Theme",
        detail: "Changes colours, the wallpaper, and the scheme."
    },
    {
        id: "bar",
        label: "Bar widget",
        detail: "Adds a widget to the bar."
    },
    {
        id: "background",
        label: "Desktop widget",
        detail: "Adds a widget to the desktop."
    },
    {
        id: "menu",
        label: "Menu entries",
        detail: "Adds entries to menus."
    }
];

var byId = {};
for (var i = 0; i < all.length; i++)
    byId[all[i].id] = all[i];

function known(id) {
    return byId[id] !== undefined;
}

function entry(id) {
    return byId[id] || {
        id: id,
        label: id,
        detail: ""
    };
}

function label(id) {
    return entry(id).label;
}

function detail(id) {
    return entry(id).detail;
}

// What the manifest asked for, split by whether this shell can honour it.
function split(declared) {
    var granted = [];
    var unknown = [];
    var seen = {};
    var list = declared || [];
    for (var i = 0; i < list.length; i++) {
        var id = list[i];
        if (typeof id !== "string" || id === "" || seen[id])
            continue;
        seen[id] = true;
        if (known(id))
            granted.push(id);
        else
            unknown.push(id);
    }
    return {
        granted: granted,
        unknown: unknown
    };
}

function grantedList(declared) {
    return split(declared).granted;
}

function has(declared, id) {
    return split(declared).granted.indexOf(id) >= 0;
}

// A manifest that declares nothing is not a manifest that can do nothing: the shell runs the
// plugin with everything this session can reach. Saying so is the only honest option.
function declaresNothing(declared) {
    return (declared || []).length === 0;
}

function summary(declared) {
    var split_ = split(declared);
    if (declaresNothing(declared))
        return "Full access";
    if (split_.unknown.length > 0)
        return split_.granted.length + " of " + (split_.granted.length + split_.unknown.length) + " granted";
    if (split_.granted.length === 1)
        return "1 capability";
    return split_.granted.length + " capabilities";
}
