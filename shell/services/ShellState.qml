pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.Images
import qs.components
import qs.services
import qs.utils

Singleton {
    id: root

    readonly property string _faceFile: `${Paths.home}/.face`
    property ShellRoot shellRoot
    property bool faceExists: IUtils.fileExists(_faceFile)
    readonly property string facePath: faceExists ? _faceFile : ""
    property int faceRevision: 0

    function anySidebarOpen(): bool {
        return states.instances.some(s => s.sidebar);
    }

    function forScreen(screen: ShellScreen): ScreenState {
        for (const s of states.instances)
            if (s.modelData === screen)
                return s;
        return null;
    }

    function forActive(): ScreenState {
        const mon = Kwin.focusedMonitor;
        for (const s of states.instances)
            if (Kwin.monitorFor(s.modelData) === mon)
                return s;
        return null;
    }

    function componentsFor(screen: ShellScreen): Components {
        for (const c of components.instances)
            if (c.modelData === screen)
                return c;
        return null;
    }

    function componentsForActive(): Components {
        const mon = Kwin.focusedMonitor;
        for (const c of components.instances)
            if (Kwin.monitorFor(c.modelData) === mon)
                return c;
        return null;
    }

    FileView {
        id: faceWatch

        path: root._faceFile
        watchChanges: true
        preload: false
        printErrors: false
        onFileChanged: {
            const exists = IUtils.fileExists(root._faceFile);
            const wasExisting = root.faceExists;
            root.faceExists = exists;
            if (wasExisting && exists)
                root.faceRevision++;
        }
    }

    Variants {
        id: states

        model: Screens.screens

        ScreenState {}
    }

    Variants {
        id: components

        model: Screens.screens

        Components {}
    }

    component Components: QtObject {
        required property ShellScreen modelData

        property var background
        property var rootWindow
        property var interactionWrapper
        property var bar
        property var panels

        function find(name: string, rootItem: Item): var {
            return CUtils.findChild(rootItem ?? rootWindow?.contentItem, name);
        }

        function findAll(name: string, rootItem: Item): var {
            return CUtils.findChildren(rootItem ?? rootWindow?.contentItem, name);
        }

        function findMatching(pattern: string, rootItem: Item): var {
            return CUtils.findChildrenMatching(rootItem ?? rootWindow?.contentItem, pattern);
        }
    }

    component ComponentRef: QtObject {
        required property ShellScreen screen
        required property string slot
        required property var component

        readonly property QtObject target: ShellState.componentsFor(screen)

        onTargetChanged: {
            if (target)
                target[slot] = component;
        }
        Component.onDestruction: {
            if (target && target[slot] === component)
                target[slot] = null;
        }
    }
}
