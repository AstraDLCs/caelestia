# What's New assets

Media for the What's New window. The entries themselves are declared in
`shell/modules/whatsnew/Entries.qml`; this directory only holds the files they
point at.

## Adding an entry

Append an object to the end of `list` in `Entries.qml`:

```qml
{
    "id": "some_short_handle",
    "revision": 16,
    "version": "2.7.0",
    "date": "2026-11-08",
    "category": "new",
    "featured": true,
    "icon": "extension",
    "title": qsTr("A headline"),
    "description": qsTr("The full text, shown under the title."),
    "settingsPage": "appearance",
    "settingsSubPage": "cursor",
    "mediaUrl": "some_screenshot.png",
    "mediaCaption": qsTr("What the screenshot shows."),
    "url": "https://github.com/caelestia-kde/caelestia/releases/tag/v2.7.0"
}
```

- `id` - a stable handle. Never reuse or rename one.
- `revision` - higher than every entry above it. Revisions are what the shell
  records acknowledgement against, so changing one either re-shows the entry to
  everybody or hides it from them. Never renumber or reorder a shipped entry.
  Pruning entries from the list is fine; acknowledged revisions that no longer
  match an entry are ignored.
- `version` - the release the entry shipped in. Consecutive entries with the
  same version are grouped under one heading, so a release's entries have to sit
  together in the list. Versions never go backwards down the file.
- `date` - that release's date, `YYYY-MM-DD`, shown beside the version and in
  the window header. Every entry in a release carries the same date.
- `icon` - a Material icon name. Optional.
- `title`, `description` - wrapped in `qsTr()` so lupdate can extract them.
  Write the description as one or two sentences a user can scan: name the
  surface and the action, keep it under about 120 characters, and leave out
  "now", "seamless", "comprehensive" and benefit clauses. Cards show the whole
  description wrapped, so keep it short enough to scan.
- `category` - `"new"`, `"improved"` or `"fixed"`. Optional; missing or unknown
  values fall back to the neutral "Update" group so older entries keep
  rendering. Categories are change types, not product areas.
- `featured` - set it on the one entry a release should lead with. Optional.
  The latest release's featured entry is shown as the hero highlight; if none
  is marked, the newest entry of the latest release is used. Older releases'
  featured entries render as normal cards. Do not mark more than one entry per
  version.
- `settingsPage`, `settingsSubPage` - the Nexus category key and an optional
  page or subpage inside that category that the card's "Open in Settings"
  button opens, for example `"appearance"` and `"cursor"`. Optional; the keys
  must exist in `shell/modules/nexus/PageCompRegistry.qml`, and a subpage must
  belong to its category.
- `mediaUrl` - a filename in this directory, or `root:/assets/...` to point at a
  shared shell asset. `.mp4`, `.webm`, `.mkv`, `.avi` and `.mov` play muted on a
  loop with a pause control; anything else is shown as a still. Optional; an
  entry with media gets a preview toggle and expands in place.
- `mediaCaption` - a sentence describing the media, wrapped in `qsTr()`. Optional;
  shown under the media and used as its accessible name.
- `mediaTransparent` - set it when the media should not get the backing panel.
  Optional.
- `url` - a web page opened by a "Learn more" link on the entry, normally the
  entry's release page. Optional. The window header's "Release notes" button
  opens the installed release's page.

`.github/scripts/test_repo_integrity.py` fails the build when a revision is
duplicated or out of order, a version or date is missing or goes backwards, an
id is duplicated, a title, description or media caption is not wrapped for
extraction, a category is unknown or a version marks more than one featured
entry, a link is not an `https://` URL, a settings link names no Nexus page, a
media path escapes this directory, or a media file does not exist.

## State

Acknowledgement is stored in `~/.local/state/caelestia/whatsnew.json`:

```json
{ "schemaVersion": 1, "acknowledged": [9, 10, 11], "showAfterUpdate": true }
```

Engaging with an entry (opening its media preview, opening its settings page, or
following its link) adds its revision to that list. "Mark all as read"
acknowledges every entry without closing the window, and closing the window
acknowledges the rest: a user who dismisses the window has seen it, and handing
them the same release again at the next login is the bug this guards against.
`showAfterUpdate` is the window's own opt-out switch; with it off the window
stays away until it is opened from its keybind or the `whatsnew` IPC target.
Revisions that no longer match an entry are ignored, so pruning an old entry
neither re-shows nor hides anything for a user who already acknowledged it.

## Layout

The window leads with the latest release's featured entry, then groups the
remaining entries into `New`, `Improved` and `Fixed` sections that can be
filtered. Entries without media are complete on their own: the hero draws a
category-tinted glyph panel from the entry icon, and cards stay text-led.
Older releases appear below the latest one with their own version heading,
newest first.
