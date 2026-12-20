.pragma library

var builtinLabels = {
    "logout": "Log out",
    "shutdown": "Shut down",
    "sleep": "Sleep",
    "hibernate": "Hibernate",
    "reboot": "Restart",
    "lock": "Lock",
    "changeUser": "Switch user"
};

function resolve(entry, defaultLabels) {
    if (!entry)
        return "";
    var label = entry.label || "";
    var id = entry.id || "";
    if (label.length > 0 && label !== builtinLabels[id])
        return label;
    return defaultLabels[id] || label;
}
