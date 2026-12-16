pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string systemDir: "/usr/lib/caelestia/scripts"

    property var paths: ({})
    property bool resolved: false

    readonly property var candidates: [
        {
            "name": "quickshare_setup.sh",
            "path": root.systemDir + "/quickshare_setup.sh"
        },
        {
            "name": "quickshare_setup.sh",
            "path": Quickshell.shellPath("scripts/quickshare_setup.sh")
        },
        {
            "name": "ollama_setup.sh",
            "path": root.systemDir + "/ollama_setup.sh"
        },
        {
            "name": "ollama_setup.sh",
            "path": Quickshell.shellPath("scripts/ollama_setup.sh")
        },
        {
            "name": "face_auth_setup.sh",
            "path": root.systemDir + "/face_auth_setup.sh"
        },
        {
            "name": "face_auth_setup.sh",
            "path": Quickshell.shellPath("scripts/face_auth_setup.sh")
        }
    ]

    readonly property string ownershipCheck: [
        'PATH=/usr/sbin:/usr/bin:/sbin:/bin; export PATH',
        'for pair in "$@"; do',
        '    name="${pair%%|*}"',
        '    path="${pair#*|}"',
        '    [ -f "$path" ] && [ ! -L "$path" ] || continue',
        '    owner="$(/usr/bin/stat -c %u "$path" 2>/dev/null)" || continue',
        '    mode="$(/usr/bin/stat -c %a "$path" 2>/dev/null)" || continue',
        '    [[ "$owner" == 0 && "$mode" =~ ^[0-7]+$ ]] || continue',
        '    (( (8#$mode & 8#022) == 0 )) || continue',
        '    printf "%s=%s\\n" "$name" "$path"',
        'done'
    ].join("\n")

    function path(name: string): string {
        return root.paths[name] || "";
    }

    function has(name: string): bool {
        return root.path(name) !== "";
    }

    Component.onCompleted: resolveProc.running = true

    Process {
        id: resolveProc

        command: ["/bin/bash", "-c", root.ownershipCheck, "_"].concat(root.candidates.map(candidate => candidate.name + "|" + candidate.path))

        stdout: SplitParser {
            onRead: line => {
                const split = line.indexOf("=");
                if (split < 1)
                    return;

                const name = line.slice(0, split);
                if (root.paths[name])
                    return;

                const accepted = {};
                accepted[name] = line.slice(split + 1);
                root.paths = Object.assign({}, root.paths, accepted);
            }
        }
        onExited: root.resolved = true
    }
}
