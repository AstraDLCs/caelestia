pragma Singleton

import QtQuick
import Quickshell
import "PluginCatalog.js" as Catalog
import "PluginCapabilities.js" as Capabilities
import "PluginTeam.js" as Team

// What the plugin pages call the store's categories, the capabilities and the provenance
// marker, in the reader's language. The JavaScript modules keep the ids and the English words
// because search and the manifest contract read them; these are only what is put on screen,
// and an id this list does not know falls back to the module's own word.
Singleton {
    function category(id: string): string {
        switch (id) {
        case "appearance":
            return qsTr("Appearance");
        case "widgets":
            return qsTr("Widgets");
        case "utilities":
            return qsTr("Utilities");
        case "fun":
            return qsTr("Fun");
        }
        return Catalog.categoryLabel(id);
    }

    function capability(id: string): string {
        switch (id) {
        case "process":
            return qsTr("Commands");
        case "files:read":
            return qsTr("Reads files");
        case "files:write":
            return qsTr("Writes files");
        case "network":
            return qsTr("Network");
        case "session":
            return qsTr("Session");
        case "clipboard":
            return qsTr("Clipboard");
        case "notify":
            return qsTr("Notifications");
        case "theme":
            return qsTr("Theme");
        case "bar":
            return qsTr("Bar widget");
        case "background":
            return qsTr("Desktop widget");
        case "menu":
            return qsTr("Menu entries");
        }
        return Capabilities.label(id);
    }

    function capabilityDetail(id: string): string {
        switch (id) {
        case "process":
            return qsTr("Runs commands and opens applications.");
        case "files:read":
            return qsTr("Reads files outside its own folder.");
        case "files:write":
            return qsTr("Writes files outside its own folder.");
        case "network":
            return qsTr("Sends and receives data over the network.");
        case "session":
            return qsTr("Can lock, log out, suspend, or restart.");
        case "clipboard":
            return qsTr("Reads what you copy, and writes to it.");
        case "notify":
            return qsTr("Posts notifications.");
        case "theme":
            return qsTr("Changes colours, the wallpaper, and the scheme.");
        case "bar":
            return qsTr("Adds a widget to the bar.");
        case "background":
            return qsTr("Adds a widget to the desktop.");
        case "menu":
            return qsTr("Adds entries to menus.");
        }
        return Capabilities.detail(id);
    }

    // Capabilities.summary in the reader's language, with the count inflected.
    function capabilitySummary(declared: var): string {
        if (Capabilities.declaresNothing(declared))
            return qsTr("Full access");
        const split = Capabilities.split(declared);
        if (split.unknown.length > 0)
            return qsTr("%1 of %2 granted").arg(split.granted.length).arg(split.granted.length + split.unknown.length);
        return qsTr("%n capability(s)", "", split.granted.length);
    }

    // Team.mark with its words in the reader's language; the icon and prominence are kept.
    function mark(official: bool): var {
        const base = Team.mark(official);
        return {
            text: official ? qsTr("Official") : qsTr("Community"),
            icon: base.icon,
            prominent: base.prominent,
            detail: official ? qsTr("Made by the Caelestia plugin maintainers.") : qsTr("Made by a community contributor, not the Caelestia maintainers.")
        };
    }

    function origin(source: string): string {
        return Team.originMark(source) !== "" ? qsTr("Ships with Caelestia") : "";
    }
}
