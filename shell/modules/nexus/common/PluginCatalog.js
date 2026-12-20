.pragma library

// The order the store groups plugins in. A category is a noun the reader picks, not a rank.
var categories = ["appearance", "widgets", "utilities", "fun"];

// What each category is called on screen: the store's ids are the contract, these are only the
// words, in the same plain-English vocabulary the capability list uses.
var categoryNames = {
    appearance: "Appearance",
    widgets: "Widgets",
    utilities: "Utilities",
    fun: "Fun"
};

var provenance = ["official", "community"];

function categoryLabel(id) {
    return categoryNames[id] || id;
}

function textOf(value) {
    return typeof value === "string" ? value : "";
}

function isOfficial(entry) {
    return !!entry && entry.official === true;
}

function searchText(entry) {
    return [
        textOf(entry.name),
        textOf(entry.description),
        textOf(entry.authorName),
        textOf(entry.category),
        textOf(entry.type),
        (entry.keywords || []).join(" "),
        isOfficial(entry) ? "official" : "community"
    ].join(" ").toLowerCase();
}

// Every word of the query has to appear somewhere in what the entry says about itself.
// Nothing typed matches everything, so an empty field is not a filter.
function matches(entry, query) {
    if (!query)
        return true;
    var words = String(query).toLowerCase().split(/\s+/).filter(function(word) {
        return word !== "";
    });
    if (words.length === 0)
        return true;
    var haystack = searchText(entry);
    for (var i = 0; i < words.length; i++) {
        if (haystack.indexOf(words[i]) === -1)
            return false;
    }
    return true;
}

// The chips a catalogue offers: both sides of provenance, then one per category its
// entries actually use, in the store's own order.
function facets(entries) {
    var present = [];
    var list = entries || [];
    for (var c = 0; c < categories.length; c++) {
        var id = categories[c];
        for (var i = 0; i < list.length; i++) {
            if (list[i].category === id) {
                present.push(id);
                break;
            }
        }
    }
    return {
        provenance: provenance.slice(),
        categories: present
    };
}

// Chips are on or off. The two provenance chips and the category chips each OR within
// their group and the groups AND, so Official together with Widgets asks for official
// widgets, and no chip at all asks for everything.
function filter(entries, active) {
    var chosen = active || [];
    var official = chosen.indexOf("official") !== -1;
    var community = chosen.indexOf("community") !== -1;
    var cats = [];
    for (var i = 0; i < chosen.length; i++) {
        if (categories.indexOf(chosen[i]) !== -1)
            cats.push(chosen[i]);
    }
    if (!official && !community && cats.length === 0)
        return (entries || []).slice();

    var out = [];
    var list = entries || [];
    for (var e = 0; e < list.length; e++) {
        var entry = list[e];
        if (official || community) {
            if (isOfficial(entry) ? !official : !community)
                continue;
        }
        if (cats.length > 0 && cats.indexOf(entry.category) === -1)
            continue;
        out.push(entry);
    }
    return out;
}

function byName(a, b) {
    return String(a.name || "").localeCompare(String(b.name || ""));
}

function byProvenance(a, b) {
    if (isOfficial(a) !== isOfficial(b))
        return isOfficial(a) ? -1 : 1;
    return byName(a, b);
}

// The date a plugin last changed, in milliseconds, or NaN when there is none to read. A page
// showing one record passes the date it already read, which is why the text counts too.
function updatedMs(value) {
    var stamp = typeof value === "string" ? value : textOf(value && value.updated);
    if (stamp === "")
        return NaN;
    var ms = new Date(stamp).getTime();
    return isNaN(ms) ? NaN : ms;
}

// Newest first; entries with no date the index could give fall below the dated ones and
// keep the official-first order among themselves, so the list is never arbitrary.
function byUpdated(a, b) {
    var ma = updatedMs(a);
    var mb = updatedMs(b);
    if (isNaN(ma) !== isNaN(mb))
        return isNaN(ma) ? 1 : -1;
    if (!isNaN(ma) && ma !== mb)
        return mb - ma;
    return byProvenance(a, b);
}

function sort(entries, mode) {
    var out = (entries || []).slice();
    if (mode === "name")
        out.sort(byName);
    else if (mode === "updated")
        out.sort(byUpdated);
    else
        out.sort(byProvenance);
    return out;
}
