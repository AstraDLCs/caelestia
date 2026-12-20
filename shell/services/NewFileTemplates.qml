pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property list<var> templates: []
    property bool scanned: false
    readonly property list<var> items: builtins().concat(templates)

    function builtins(): var {
        return [
            { kind: "folder", label: qsTr("Folder…"), icon: "create_new_folder", name: qsTr("New Folder"), source: "" },
            { kind: "file", label: qsTr("Text File…"), icon: "description", name: qsTr("Text File") + ".txt", source: "" },
            { kind: "file", label: qsTr("Empty File…"), icon: "draft", name: qsTr("Empty File"), source: "" },
            { kind: "file", label: qsTr("HTML File…"), icon: "html", name: qsTr("HTML File") + ".html", source: "" }
        ];
    }

    function iconFor(fileName: string): string {
        const ext = fileName.includes(".") ? fileName.split(".").pop().toLowerCase() : "";
        if (["odt", "doc", "docx", "rtf"].includes(ext))
            return "article";
        if (["ods", "xls", "xlsx", "csv"].includes(ext))
            return "table";
        if (["odp", "ppt", "pptx"].includes(ext))
            return "slideshow";
        if (["odg", "svg"].includes(ext))
            return "draw";
        if (["html", "htm"].includes(ext))
            return "html";
        if (["txt", "md"].includes(ext))
            return "description";
        return "draft";
    }

    function decodeSource(raw: string): string {
        if (!raw.startsWith("file://"))
            return raw;
        try {
            return decodeURIComponent(raw.substring(7));
        } catch (e) {
            return raw.substring(7);
        }
    }

    function parse(text: string): void {
        const next = [];
        const lines = text.split("\n");
        for (const line of lines) {
            const parts = line.split("\t");
            if (parts.length < 3 || !parts[2])
                continue;
            const source = decodeSource(parts[2]);
            const fileName = source.split("/").pop();
            if (!fileName || fileName === "." || fileName === "..")
                continue;
            const label = parts[1].replace(/[\s.…]+$/, "");
            if (!label)
                continue;
            const ext = fileName.includes(".") ? fileName.substring(fileName.lastIndexOf(".")) : "";
            next.push({
                kind: "file",
                label: label + "…",
                icon: iconFor(fileName),
                name: parts[0] === "D" ? qsTr("New Document") + ext : fileName,
                source: source
            });
        }
        next.sort((a, b) => a.label.localeCompare(b.label));
        templates = next;
    }

    function refresh(): void {
        if (scanned || scanProc.running)
            return;
        scanProc.running = true;
    }

    Process {
        id: scanProc

        command: ["sh", "-c", `
            lang=\${1%%.*}
            short=\${lang%%_*}
            seen=" "
            IFS=:
            for dir in "\${XDG_DATA_HOME:-$HOME/.local/share}" \${XDG_DATA_DIRS:-/usr/local/share:/usr/share}; do
                for f in "$dir"/templates/*.desktop; do
                    [ -f "$f" ] || continue
                    base=\${f##*/}
                    case "$seen" in *" $base "*) continue ;; esac
                    seen="$seen$base "
                    awk -F= -v lang="$lang" -v short="$short" -v dir="\${f%/*}" '
                        { sub(/\\r$/, "") }
                        /^\\[/ { main = ($0 == "[Desktop Entry]"); next }
                        !main { next }
                        $1 == "Type" { type = $2 }
                        $1 == "Hidden" && $2 == "true" { hidden = 1 }
                        $1 == "URL" { url = substr($0, 5) }
                        $1 == "Name" { name = substr($0, 6) }
                        $1 == "Name[" lang "]" { local = substr($0, length($1) + 2) }
                        $1 == "Name[" short "]" && local == "" { local = substr($0, length($1) + 2) }
                        END {
                            if (type != "Link" || hidden || url == "") exit
                            if (substr(url, 1, 1) != "/" && substr(url, 1, 7) != "file://") url = dir "/" url
                            outName = (local != "" ? local : name)
                            gsub(/[\\t\\r\\n]/, "", outName)
                            gsub(/[\\t\\r\\n]/, "", url)
                            printf "D\\t%s\\t%s\\n", outName, url
                        }' "$f"
                done
            done
            tdir=$(xdg-user-dir TEMPLATES 2>/dev/null)
            if [ -n "$tdir" ] && [ "$tdir" != "$HOME" ] && [ -d "$tdir" ]; then
                tab=$(printf '\\t')
                nl=$(printf '\\n_')
                nl=\${nl%_}
                for f in "$tdir"/*; do
                    [ -f "$f" ] || continue
                    n=\${f##*/}
                    case "$n" in *"$tab"*|*"$nl"*) continue ;; esac
                    printf "F\\t%s\\t%s\\n" "\${n%.*}" "$f"
                done
            fi
        `, "sh", Qt.locale().name]

        stdout: StdioCollector {
            onStreamFinished: {
                root.scanned = true;
                root.parse(text);
            }
        }
    }
}
