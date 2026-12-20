# Catalogues

`caelestia_<code>.ts` files are Qt Linguist catalogues for the shell UI. English
is the source language and needs no catalogue of its own; a new one is generated
from the sources by the script below.

`caelestia_<code>.qm` next to each source is the compiled catalogue, committed
so that a build without Qt's Linguist tools still ships every language rather
than silently falling back to English. The script below recompiles it; do not
edit it by hand.

Refresh them after changing `qsTr()` strings, or start a new language:

```bash
tools/update-translations.sh          # update every catalogue here
tools/update-translations.sh es       # add Spanish
```

Translations are also synchronized with Crowdin via
[`.github/workflows/crowdin.yml`](../../.github/workflows/crowdin.yml) (on pushes
to `dev` and daily at `03:00 UTC`), arriving here as a pull request.

Crowdin notes:

- `import_eq_suggestions: true` and `auto_approve_imported: true` are enabled so
  translations identical to the source text (e.g., `"Ollama"`) are uploaded and
  approved instead of being skipped.
- Wait more than 30 minutes between manual download runs; otherwise Crowdin
  returns the previous cached build if no source file has changed.
