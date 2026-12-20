import QtQuick
import QtTest
import Caelestia.Models

TestCase {
    id: root
    name: "AppDb"

    Component {
        id: desktopEntry
        QtObject {
            property string id: "org.example.Test"
            property string name: "Example"
            property string comment
            property string execString
            property string startupClass
            property list<string> categories
            property list<string> keywords
            property string genericName
        }
    }

    AppDb {
        id: db
        path: ""
        favouriteApps: []
        entries: []
    }

    function test_destroyedBeforeRebuild() {
        const gone = desktopEntry.createObject(root);
        const kept = desktopEntry.createObject(root, { id: "org.example.Kept" });
        db.entries = [gone, kept];
        gone.destroy();
        tryVerify(() => db.alphaApps.length === 1);
        compare(db.alphaApps[0], kept);
        compare(db.apps.length, 1);
        compare(db.apps[0].entry, kept);
        db.entries = [];
        kept.destroy();
        tryVerify(() => db.apps.length === 0);
    }

    function test_destroyedEntry() {
        const app = desktopEntry.createObject(root);
        db.entries = [app];
        tryVerify(() => db.alphaApps.length === 1);
        db.entries = [];
        app.destroy();
        tryVerify(() => db.apps.length === 0);
        compare(db.alphaApps.length, 0);
    }

    function test_replacedEntry() {
        const old = desktopEntry.createObject(root);
        db.entries = [old];
        tryVerify(() => db.alphaApps.length === 1);
        const replacement = desktopEntry.createObject(root, { name: "Replacement" });
        db.entries = [replacement];
        tryVerify(() => db.alphaApps[0] === replacement, 1200);
        old.destroy();
        tryVerify(() => !Qt.isQtObject(old));
        compare(db.alphaApps[0], replacement);
        db.entries = [];
        replacement.destroy();
        tryVerify(() => db.apps.length === 0);
    }
}
