pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtCore
import Caelestia.Config
import qs.components.controls
import qs.services
import "PluginManifest.js" as Manifest

ColumnLayout {
    id: root

    required property string pluginId

    property var schema: PluginLoader.settingsSchemaFor(root.pluginId)
    property var values: ({})
    property bool dirty: false

    readonly property var groups: Manifest.settingsByGroup(root.schema)

    signal edited

    function defaultFor(field): var {
        if (field.defaultValue !== undefined)
            return field.defaultValue;
        if (field.type === "toggle")
            return false;
        if (field.type === "text")
            return "";
        if (field.type === "enum")
            return (field.options ?? []).length > 0 ? field.options[0] : "";
        return 0;
    }

    /// A value written by Qt's Settings comes back as text, whatever it was stored as, so a
    /// stored toggle would read as "true" and never as true. Read each one as the type the
    /// manifest declared it to be.
    function coerce(field, value): var {
        if (value === undefined || value === null)
            return root.defaultFor(field);
        if (field.type === "toggle")
            return value === true || value === "true";
        if (field.type === "number")
            return Number(value);
        return value;
    }

    function loadValues(): void {
        const next = {};
        for (const field of root.schema)
            next[field.id] = root.coerce(field, pSettings.value(field.id, root.defaultFor(field)));
        root.values = next;
        root.dirty = false;
    }

    function valueOf(id, fallback): var {
        return root.values[id] !== undefined ? root.values[id] : fallback;
    }

    function setValue(id, value): void {
        pSettings.setValue(id, value);
        const next = Object.assign({}, root.values);
        next[id] = value;
        root.values = next;
        root.dirty = true;
        applyTimer.restart();
        root.edited();
    }

    /// Writes the values the form is holding and lets the plugin re-read them. They land
    /// together, once the person stops moving a slider, instead of once per step.
    function apply(): void {
        applyTimer.stop();
        if (!root.dirty)
            return;
        pSettings.sync();
        PluginLoader.applySettings(root.pluginId);
        root.dirty = false;
    }

    function resetAll(): void {
        for (const field of root.schema)
            pSettings.setValue(field.id, root.defaultFor(field));
        root.loadValues();
        root.dirty = true;
        root.apply();
    }

    spacing: Tokens.spacing.medium
    visible: root.schema.length > 0

    onPluginIdChanged: root.loadValues()
    onSchemaChanged: root.loadValues()
    Component.onCompleted: root.loadValues()
    Component.onDestruction: root.apply()

    Settings {
        id: pSettings

        category: "Plugin_" + root.pluginId
    }

    Timer {
        id: applyTimer

        interval: 400
        onTriggered: root.apply()
    }

    Repeater {
        model: root.groups

        delegate: SettingsSection {
            id: groupSection

            required property var modelData

            Layout.fillWidth: true
            title: groupSection.modelData.name

            Repeater {
                model: groupSection.modelData.fields

                delegate: PluginSettingRow {
                    required property var modelData

                    Layout.fillWidth: true
                    field: modelData
                    current: root.valueOf(modelData.id, root.defaultFor(modelData))
                    enabled: Manifest.settingEnabled(modelData, root.schema, root.values)
                    onEdited: value => root.setValue(modelData.id, value)
                }
            }
        }
    }
}
