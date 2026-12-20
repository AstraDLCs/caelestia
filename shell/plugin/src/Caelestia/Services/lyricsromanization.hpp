#pragma once

#include <qstring.h>

namespace caelestia::services::lyricsromanization {

bool available();

// Transform only the requested South Asian scripts, preserving all other text.
QString romanize(const QString& text);

} // namespace caelestia::services::lyricsromanization
