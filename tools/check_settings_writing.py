#!/usr/bin/env python3
"""Check Nexus labels against the Android and Apple settings guidance.

Rules, each traceable to a guideline:
  * no parentheticals in a label -- a label is a name, not a sentence
  * sentence case, not Title Case
  * no generic verbs (Set, Change, Edit, Modify, Manage, Use, Select, Choose)
  * no negative phrasing (Don't, Do not, Never)
  * no developer notes in user-facing strings
  * "requires restart" is a badge, not a sentence in the supporting text
  * American spelling, since the shell's text is written in US English
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

NEXUS = Path(__file__).resolve().parents[1] / "shell" / "modules" / "nexus"

LABEL = re.compile(r'(?m)^[ \t]*(?:label|text|title):\s*qsTr\("([^"]*)"\)')
SUPPORTING = re.compile(r'(?m)^[ \t]*(?:subtext|status|description):\s*qsTr\("([^"]*)"\)')
GENERIC_VERBS = ("Set ", "Change ", "Edit ", "Modify ", "Manage ", "Use ", "Select ", "Choose ",
                 "Set the", "Change the")
NEGATIVE = ("Don't ", "Never ")
DEVELOPER_TERMS = ("TODO", "FIXME", "WIP", "XXX")
DEVELOPER_NOTES = (
    (re.compile(r"\bconfig (file|directory|folder)\b", re.I), "points at a config file"),
    (re.compile(r"\b\w+\.(json|conf|ini)\b", re.I), "names a config file"),
    (re.compile(r"\b[a-z]+[A-Z][A-Za-z]*\b"), "names a config key"),
    (re.compile(r"\b(the two disagree|the shell follows|does not reach|would only)\b", re.I), "explains the implementation"),
)
NOT_CONFIG_KEYS = {"iCal"}
BRITISH = {
    "colour": "color",
    "colours": "colors",
    "behaviour": "behavior",
    "behaviours": "behaviors",
    "centre": "center",
    "centres": "centers",
    "favourite": "favorite",
    "favourites": "favorites",
    "visualiser": "visualizer",
    "visualisers": "visualizers",
    "neighbour": "neighbor",
    "neighbours": "neighbors",
    "recognise": "recognize",
    "customise": "customize",
    "organise": "organize",
    "initialise": "initialize",
    "normalise": "normalize",
    "optimise": "optimize",
    "minimise": "minimize",
    "maximise": "maximize",
    "prioritise": "prioritize",
    "analyse": "analyze",
    "licence": "license",
    "catalogue": "catalog",
    "dialogue": "dialog",
    "grey": "gray",
    "whilst": "while",
    "amongst": "among",
    "towards": "toward",
    "cancelled": "canceled",
    "labelled": "labeled",
}
ALLOWED_LABELS = {
    "Discord Rich Presence",
    "Do not disturb while sharing",
    "Do not disturb changes",
    "Pill / Dynamic Island",
}
RESTART_PROSE = re.compile(r"require[sd]? (a )?(shell )?restart", re.I)
PROPER_NOUNS = {
    "kde", "hdr", "osd", "vpn", "ssid", "ai", "kwin", "github", "discord", "openai", "claude",
    "ollama", "gemini", "openrouter", "pacman", "flatpak", "usb", "ipv4", "ipv6", "dns", "pac",
    "nvidia", "amd", "intel", "caelestia", "nexus", "quickshell", "qt", "wallhaven",
    "caskaydiacove", "jetbrainsmono", "rubik", "google", "sans", "flex", "pitch", "hf", "dx",
    "better", "blur", "krohnkite", "plasma", "orca", "browser", "mime", "gpu", "cpu", "ram",
    "ldap", "socks", "http", "https", "pac", "ics", "ical", "arpc", "cli", "rpc", "steamgriddb",
}


def is_title_case(label: str) -> bool:
    words = [w for w in re.findall(r"[A-Za-z][A-Za-z'-]*", label)]
    if len(words) < 3:
        return False
    capped = [w for w in words[1:] if w[0].isupper()]
    if not capped:
        return False
    return all(w.lower() in PROPER_NOUNS for w in capped) is False and len(capped) == len(words) - 1


def check_file(path: Path) -> list[str]:
    problems = []
    text = path.read_text(encoding="utf-8")
    rel = path.relative_to(NEXUS.parents[2])
    for match in LABEL.finditer(text):
        value = match.group(1)
        line = text[: match.start()].count("\n") + 1
        where = f"{rel}:{line}"
        if value in ALLOWED_LABELS:
            continue
        if "(" in value and ")" in value:
            problems.append(f'{where}: label has a parenthetical: "{value}"')
        if any(value.startswith(v) for v in GENERIC_VERBS):
            problems.append(f'{where}: label starts with a generic verb: "{value}"')
        if any(value.startswith(v) for v in NEGATIVE):
            problems.append(f'{where}: label is phrased negatively: "{value}"')
        if is_title_case(value):
            problems.append(f'{where}: label is Title Case, not sentence case: "{value}"')
        for word in re.findall(r"[A-Za-z]+", value):
            if word.lower() in BRITISH:
                problems.append(
                    f'{where}: British spelling "{word}" (use "{BRITISH[word.lower()]}"): "{value}"'
                )
        for term in DEVELOPER_TERMS:
            if term in value.lower() and term not in ("blur", "better"):
                problems.append(f'{where}: developer term in user-facing text: "{value}"')
        if RESTART_PROSE.search(value):
            problems.append(f'{where}: "requires restart" belongs in a badge, not in text: "{value}"')
    for match in SUPPORTING.finditer(text):
        value = match.group(1)
        line = text[: match.start()].count("\n") + 1
        where = f"{rel}:{line}"
        for term in DEVELOPER_TERMS:
            if term in value.lower() and term not in ("blur", "better"):
                problems.append(f'{where}: developer term in user-facing text: "{value}"')
        for pattern, reason in DEVELOPER_NOTES:
            found = [m.group(0) for m in pattern.finditer(value) if m.group(0) not in NOT_CONFIG_KEYS]
            if found:
                problems.append(f'{where}: developer note ({reason}: {found[0]}): "{value}"')
        for word in re.findall(r"[A-Za-z]+", value):
            if word.lower() in BRITISH:
                problems.append(
                    f'{where}: British spelling "{word}" (use "{BRITISH[word.lower()]}"): "{value}"'
                )
        if RESTART_PROSE.search(value):
            problems.append(f'{where}: "requires restart" belongs in a badge, not in text: "{value}"')
    return problems


def main() -> int:
    problems = []
    for path in sorted(NEXUS.rglob("*.qml")):
        if path.name in {"PageRowIndex.qml"}:
            continue
        problems.extend(check_file(path))

    for problem in problems:
        print(problem, file=sys.stderr)
    if not problems:
        print("labels match the settings guidance")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
