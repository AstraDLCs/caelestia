import QtQuick
import "../../../shell/modules/launcher/services/mergeResults.js" as MergeResults

QtObject {
    Component.onCompleted: {
        let failures = 0;
        function expect(name, actual, wanted) {
            if (JSON.stringify(actual) !== JSON.stringify(wanted)) {
                console.error(name + ": got " + JSON.stringify(actual) + ", expected " + JSON.stringify(wanted));
                failures++;
            }
        }

        const apps = [
            { name: "Firefox" },
            { name: "Zen Browser" }
        ];
        const matches = [
            { text: "Firefox", runner: "krunner_services" },
            { text: "Files", runner: "krunner_places" },
            { text: " zen browser ", runner: "krunner_services" },
            { text: "", runner: "krunner_services" }
        ];

        const merged = MergeResults.mergeResults(apps, matches);
        expect("apps stay first", merged.slice(0, 2), apps);
        expect("duplicates are dropped", merged.map(r => r.text ?? r.name), ["Firefox", "Zen Browser", "Files"]);
        expect("no matches leaves the apps alone", MergeResults.mergeResults(apps, []), apps);
        expect("no apps returns the matches", MergeResults.mergeResults([], [{ text: "Files" }]).length, 1);
        expect("null inputs are safe", MergeResults.mergeResults(null, null), []);

        expect("null elements in apps array",
            MergeResults.mergeResults([{ name: "App1" }, null, { name: "App2" }], [{ text: "App3", runner: "test" }]).map(r => r.name ?? r.text), ["App1", "App2", "App3"]);
        expect("null elements in krunner array",
            MergeResults.mergeResults([{ name: "App1" }], [{ text: "App2", runner: "test" }, null]).map(r => r.name ?? r.text), ["App1", "App2"]);
        expect("missing name in app object kept without dedup pollution",
            MergeResults.mergeResults([{ name: "App1" }, { id: "no-name" }], []).map(r => r.name ?? r.id), ["App1", "no-name"]);
        expect("missing text in krunner match is skipped",
            MergeResults.mergeResults([{ name: "App1" }], [{ runner: "test" }]).length, 1);
        expect("undefined name does not pollute dedup Set",
            MergeResults.mergeResults([{ name: "App1" }, { name: undefined }], [{ text: "App2", runner: "test" }]).length, 3);
        expect("case-insensitive dedup: UPPER vs lowercase",
            MergeResults.mergeResults([{ name: "Firefox" }], [{ text: "FIREFOX", runner: "test" }]).length, 1);
        expect("whitespace-insensitive dedup",
            MergeResults.mergeResults([{ name: "  Firefox  " }], [{ text: "Firefox", runner: "test" }]).length, 1);
        expect("within-library duplicates preserved (apps are never deduped against each other)",
            MergeResults.mergeResults(
                [{ name: "Dup" }, { name: "Dup" }, { name: "Unique" }],
                []
            ).length, 3);
        expect("original arrays not mutated",
            ((() => { const appsOrig = [{ name: "App1" }]; const matchesOrig = [{ text: "App2", runner: "test" }]; MergeResults.mergeResults(appsOrig, matchesOrig); return [appsOrig.length, matchesOrig.length]; })()), [1, 1]);

        if (failures > 0)
            console.error(failures + " failure(s)");
        else
            console.log("all KRunner merge checks passed");

        Qt.exit(failures > 0 ? 1 : 0);
    }
}
