.pragma library

.import "PluginCapabilities.js" as Capabilities
.import "PluginTeam.js" as Team

var menuTargets = ["desktop", "launcher", "both"];

// A file the plugin folder is allowed to point at: relative, and unable to climb out of it.
function isSafeRelative(path) {
    if (typeof path !== "string" || path === "")
        return false;
    if (path.charAt(0) === "/" || path.charAt(0) === "\\")
        return false;
    if (path.indexOf("..") !== -1)
        return false;
    return true;
}

// A record with no folder of its own - a row of the store index - links nowhere, so an empty
// base is what says so.
function fileUrl(base, relative) {
    return base !== "" && base !== undefined && isSafeRelative(relative) ? "file://" + base + "/" + relative : "";
}

function flag(value) {
    return value === true || value === "true";
}

function text(value, fallback) {
    return typeof value === "string" && value !== "" ? value : (fallback === undefined ? "" : fallback);
}

function stringList(value) {
    var out = [];
    var list = value || [];
    for (var i = 0; i < list.length; i++) {
        if (typeof list[i] === "string" && list[i] !== "")
            out.push(list[i]);
    }
    return out;
}

function normalizeShellCompat(value) {
    var raw = value && typeof value === "object" ? value : {};
    return {
        min: text(raw.min),
        max: text(raw.max)
    };
}

function normalizeBarWidgets(specs, base) {
    var out = [];
    var list = specs || [];
    for (var i = 0; i < list.length; i++) {
        var spec = list[i];
        if (!spec || !text(spec.id) || !isSafeRelative(spec.component))
            continue;
        out.push({
            id: spec.id,
            name: text(spec.name, spec.id),
            icon: text(spec.icon, "widgets"),
            defaultZone: text(spec.defaultZone, "right"),
            available: spec.available === undefined ? true : !!spec.available,
            unavailableText: text(spec.unavailableText),
            componentUrl: fileUrl(base, spec.component),
            popoutUrl: fileUrl(base, spec.popout)
        });
    }
    return out;
}

function normalizeBackgroundWidgets(specs, base) {
    var out = [];
    var list = specs || [];
    for (var i = 0; i < list.length; i++) {
        var spec = list[i];
        if (!spec || !text(spec.id) || !isSafeRelative(spec.component))
            continue;
        out.push({
            id: spec.id,
            name: text(spec.name, spec.id),
            z: typeof spec.z === "number" ? spec.z : 4,
            componentUrl: fileUrl(base, spec.component)
        });
    }
    return out;
}

// A menu entry has to say what it does and where it belongs. An entry that opens a dialog
// says so in its label, which is the one menu rule a plugin author cannot be trusted to
// remember, so the label is checked instead of trusted.
// A menu label is a label, not a sentence, so a single trailing full stop goes. An ellipsis
// stays: it is how a label says choosing it asks something else first.
function trimLabel(label) {
    if (label.length > 1 && label.charAt(label.length - 1) === "." && label.charAt(label.length - 2) !== ".")
        return label.slice(0, -1);
    return label;
}

function normalizeMenuItems(specs, base) {
    var out = [];
    var list = specs || [];
    for (var i = 0; i < list.length; i++) {
        var spec = list[i];
        if (!spec || !text(spec.id) || !text(spec.action))
            continue;
        var target = menuTargets.indexOf(spec.target) >= 0 ? spec.target : "desktop";
        var keywords = [];
        for (var k = 0; k < (spec.keywords || []).length; k++) {
            if (typeof spec.keywords[k] === "string" && spec.keywords[k] !== "")
                keywords.push(spec.keywords[k]);
        }
        out.push({
            id: spec.id,
            label: trimLabel(text(spec.label, spec.id)),
            icon: text(spec.icon, ""),
            target: target,
            action: spec.action,
            keywords: keywords,
            componentUrl: fileUrl(base, spec.component)
        });
    }
    return out;
}

function normalizeSettings(specs) {
    var out = [];
    var list = specs || [];
    for (var i = 0; i < list.length; i++) {
        var spec = list[i];
        if (!spec || !text(spec.id))
            continue;
        var field = Object.assign({}, spec, {
            label: text(spec.label, spec.id),
            description: text(spec.description),
            group: text(spec.group),
            icon: text(spec.icon)
        });
        if ("default" in field) {
            field.defaultValue = field.default;
            delete field.default;
        }
        out.push(field);
    }
    return out;
}

// Settings keep their declaration order, but the sections they are drawn in follow the order
// the first field of each group named it, so a manifest reads top to bottom in the page too.
function settingsByGroup(settings) {
    var groups = [];
    var byName = {};
    for (var i = 0; i < (settings || []).length; i++) {
        var field = settings[i];
        var name = field.group === "" ? "" : field.group;
        var group = byName[name];
        if (group === undefined) {
            group = { name: name, fields: [] };
            byName[name] = group;
            groups.push(group);
        }
        group.fields.push(field);
    }
    return groups;
}

function settingEnabled(field, settings, values) {
    if (field.enabledWhen === undefined)
        return true;
    var parent = (settings || []).find(item => item.id === field.enabledWhen);
    if (!parent || parent.type !== "toggle" || parent.id === field.id) {
        console.warn("Plugin setting " + field.id + " has an invalid enabledWhen: " + field.enabledWhen);
        return false;
    }
    return values[parent.id] === true;
}

// Installing a plugin is not agreeing to run it, so a first install lands switched off. An
// update replaces the files of a plugin the person already answered for, and turning it off
// again would answer for them.
function disabledAfterInstall(disabled, id, known) {
    var list = (disabled || []).slice();
    if (known)
        return list;
    if (list.indexOf(id) === -1)
        list.push(id);
    return list;
}

// Installing a plugin that is not there yet needs no restart: it lands switched off and nothing
// has compiled its files. Replacing the files of a plugin that is running needs one - QML serves
// the compiled copy of a component by its path, so the new code would not run until the shell
// loads the whole project again. A manifest can also ask for a restart on its own account, for
// something the shell cannot reload by itself such as a KWin effect.
function restartAfterInstall(wasEnabled, manifestRestart) {
    return wasEnabled === true || manifestRestart === true;
}

// The facts a plugin record carries whichever document it was read from: a manifest in an
// installed folder, or a row of the store index. Every field is always present, so a consumer
// reads one shape and never asks which side it came from.
function facts(raw, source) {
    if (!raw || typeof raw !== "object")
        return null;

    var id = text(raw.id);
    var name = text(raw.name, id);

    var caps = Capabilities.split(raw.capabilities);
    var granted = {};
    for (var g = 0; g < caps.granted.length; g++)
        granted[caps.granted[g]] = true;

    // A manifest may name its author as a bare string, which is the name and nothing more.
    var author = raw.author && typeof raw.author === "object" ? raw.author : { name: text(raw.author) };
    var settings = normalizeSettings(raw.settings);
    var from = text(source, "user");
    var authorName = text(author.name);
    var authorUrl = text(author.url);

    return {
        id: id,
        name: name,
        version: text(raw.version),
        description: text(raw.description),
        type: text(raw.type, "quickshell"),
        icon: text(raw.icon, "extension"),
        mediaurl: text(raw.mediaurl),
        screenshots: stringList(raw.screenshots),
        source: from,
        official: Team.isOfficial(from, authorUrl, authorName, raw.official),
        restart: flag(raw.restart),
        category: text(raw.category),
        keywords: stringList(raw.keywords),
        license: text(raw.license),
        homepage: text(raw.homepage),
        repository: text(raw.repository),
        shellCompat: normalizeShellCompat(raw["shell-compat"]),
        authorName: authorName,
        authorUrl: authorUrl,
        authorHandle: Team.handleOf(authorUrl, authorName),
        settings: settings,
        settingsCount: settings.length,
        capabilities: caps.granted,
        unknownCapabilities: caps.unknown,
        granted: granted
    };
}

// The record a page reads when there is nothing to show, so reading a field needs no guard.
function blank() {
    var record = facts({}, "");
    record.type = "";
    record.ui = "";
    record.path = "";
    record.enabled = false;
    record.updated = "";
    record.barWidgets = [];
    record.backgroundWidgets = [];
    record.menuItems = [];
    return record;
}

function identifies(record) {
    return record !== null && (record.id !== "" || record.name !== "");
}

// One manifest in, one shape out, plus the files it points at inside its own folder.
function normalize(raw, path, source, disabled) {
    var base = text(path);
    if (base === "")
        return null;
    var record = facts(raw, source);
    if (!identifies(record))
        return null;
    var off = disabled || [];

    record.ui = text(raw.ui, raw.type === "quickshell" || raw.type === undefined ? "main.qml" : "");
    record.path = base;
    record.enabled = off.indexOf(record.id) === -1 && off.indexOf(record.name) === -1;
    record.barWidgets = normalizeBarWidgets(raw.barWidgets, base);
    record.backgroundWidgets = normalizeBackgroundWidgets(raw.backgroundWidgets, base);
    record.menuItems = normalizeMenuItems(raw.menuItems, base);
    return record;
}

// A row of the store index is the same record as an installed manifest, minus the folder: the
// plugin is not on disk yet, so nothing in it links anywhere, and the category and the date it
// was last changed are the store's own facts rather than the manifest's.
function fromIndex(raw) {
    var record = facts(raw, "store");
    if (!identifies(record))
        return null;

    record.path = text(raw.path, "plugins/" + record.id);
    record.ui = "";
    record.enabled = false;
    record.updated = text(raw.updated);
    record.barWidgets = normalizeBarWidgets(raw.barWidgets, "");
    record.backgroundWidgets = normalizeBackgroundWidgets(raw.backgroundWidgets, "");
    record.menuItems = normalizeMenuItems(raw.menuItems, "");
    return record;
}

// Where the plugin's entry component lives, or "" when the manifest names nothing loadable.
function entryUrl(plugin) {
    if (!plugin || plugin.ui === "")
        return "";
    return fileUrl(plugin.path, plugin.ui);
}

var imageExtensions = [".png", ".jpg", ".jpeg", ".gif", ".svg", ".webp"];
var videoExtensions = [".mp4", ".webm", ".mkv"];

function endsWithAny(value, extensions) {
    var lower = (value || "").toLowerCase();
    for (var i = 0; i < extensions.length; i++) {
        var suffix = extensions[i];
        if (lower.length >= suffix.length && lower.lastIndexOf(suffix) === lower.length - suffix.length)
            return true;
    }
    return false;
}

function isImage(value) {
    return endsWithAny(value, imageExtensions);
}

function isVideo(value) {
    return endsWithAny(value, videoExtensions);
}

// A manifest names its icon and preview as a path beside itself. A store entry names the same
// things relative to the index it came from, which is why one of the two bases is always empty.
// A base that does not end in a slash still has to be joined without running the two together.
function assetUrl(value, localBase, remoteBase) {
    if (typeof value !== "string" || value === "" || value === "default")
        return "";
    if (/^https?:\/\//i.test(value) || /^file:\/\//i.test(value))
        return value;
    if (value.charAt(0) === "/")
        return "file://" + value;
    if (localBase !== "" && localBase !== undefined)
        return "file://" + localBase + "/" + value;
    const base = typeof remoteBase === "string" ? remoteBase : "";
    if (base === "")
        return value;
    return base + (base.charAt(base.length - 1) === "/" ? "" : "/") + value;
}

function iconUrl(value, localBase, remoteBase) {
    return isImage(value) ? assetUrl(value, localBase, remoteBase) : "";
}

function iconText(value) {
    if (typeof value !== "string" || value === "" || value === "default" || isImage(value))
        return "extension";
    return value;
}

function mediaUrl(value, localBase, remoteBase) {
    return assetUrl(value, localBase, remoteBase);
}

function menuItemsFor(plugin, target) {
    if (!plugin || !plugin.menuItems)
        return [];
    var out = [];
    for (var i = 0; i < plugin.menuItems.length; i++) {
        var item = plugin.menuItems[i];
        if (item.target === target || item.target === "both")
            out.push(item);
    }
    return out;
}

// Whether a manifest may use a capability once it is loaded. A withheld capability is not an
// error the plugin can work around: the call it makes is refused and logged.
function may(plugin, capability) {
    if (!plugin)
        return false;
    if (Capabilities.declaresNothing(plugin.capabilities))
        return true;
    return plugin.granted[capability] === true;
}
