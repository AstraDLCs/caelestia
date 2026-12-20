.pragma library

// The store publishes the same answer in index.json, read from its CODEOWNERS. This copy is
// what a sideloaded plugin, an offline session, or an index written before the flag existed
// falls back to, so the marker never depends on a network round trip.
var maintainers = ["0xsolanaceae", "ladybug-me"];

function normalizeHandle(value) {
    var text = typeof value === "string" ? value.trim().toLowerCase() : "";
    return /^[a-z0-9][a-z0-9-]*$/.test(text) ? text : "";
}

// A display name is not a handle: "Alejandro Di Paola" must not be mistaken for one, and the
// URL is the part of a manifest a person copies from their own profile.
function handleOf(authorUrl, authorName) {
    var url = typeof authorUrl === "string" ? authorUrl : "";
    var fromUrl = /github\.com\/([A-Za-z0-9-]+)/.exec(url);
    return fromUrl ? normalizeHandle(fromUrl[1]) : normalizeHandle(authorName);
}

function isMaintainer(handle) {
    var wanted = normalizeHandle(handle);
    return wanted !== "" && maintainers.indexOf(wanted) !== -1;
}

function isOfficial(source, authorUrl, authorName, storeOfficial) {
    if (source === "bundled" || storeOfficial === true)
        return true;
    return isMaintainer(handleOf(authorUrl, authorName));
}

// What the marker says, and what it is allowed to mean. Provenance only: an official plugin
// gets the same capability notice as any other.
function mark(official) {
    return {
        text: official ? "Official" : "Community",
        icon: official ? "verified" : "groups",
        prominent: official,
        detail: official ? "Made by the Caelestia plugin maintainers." : "Made by a community contributor, not the Caelestia maintainers."
    };
}

function originMark(source) {
    return source === "bundled" ? "Ships with Caelestia" : "";
}

function searchWords(official) {
    return official ? "official" : "community";
}
