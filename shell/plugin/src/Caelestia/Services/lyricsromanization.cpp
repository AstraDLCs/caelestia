#include "lyricsromanization.hpp"

#ifdef CAELESTIA_HAVE_ICU
#include <unicode/translit.h>
#include <unicode/unistr.h>

#include <memory>
#include <string>
#endif

namespace caelestia::services::lyricsromanization {

bool available() {
#ifdef CAELESTIA_HAVE_ICU
    return true;
#else
    return false;
#endif
}

QString romanize(const QString& text) {
#ifdef CAELESTIA_HAVE_ICU
    thread_local std::unique_ptr<icu::Transliterator> s_devanagari;
    thread_local std::unique_ptr<icu::Transliterator> s_ascii;
    const auto create = [](const char* id, std::unique_ptr<icu::Transliterator>& transliterator) {
        if (!transliterator) {
            UErrorCode status = U_ZERO_ERROR;
            transliterator.reset(icu::Transliterator::createInstance(id, UTRANS_FORWARD, status));
            if (U_FAILURE(status))
                transliterator.reset();
        }
        return static_cast<bool>(transliterator);
    };
    QString result;
    result.reserve(text.size());
    for (qsizetype i = 0; i < text.size();) {
        const auto script = text.at(i).script();
        if (script != QChar::Script_Devanagari) {
            result += text.at(i++);
            continue;
        }
        const qsizetype start = i++;
        while (i < text.size() && text.at(i).script() == script)
            ++i;
        QString word = text.mid(start, i - start);
        auto& transliterator = s_devanagari;
        const char* id = "Devanagari-Latin";
        if (!create(id, transliterator) || !create("Latin-ASCII", s_ascii)) {
            result += word;
            continue;
        }
        auto converted = icu::UnicodeString::fromUTF8(word.toStdString());
        transliterator->transliterate(converted);
        std::string utf8;
        converted.toUTF8String(utf8);
        word = QString::fromStdString(utf8);
        if (word.size() > 1 && word.endsWith(QLatin1Char('a')))
            word.chop(1);
        word.replace(QStringLiteral("c"), QStringLiteral("ch"));
        word.replace(QChar(0x015b), QStringLiteral("sh"));
        word.replace(QChar(0x1e63), QStringLiteral("sh"));
        word.replace(QChar(0x1e41), QStringLiteral("n"));
        converted = icu::UnicodeString::fromUTF8(word.toStdString());
        s_ascii->transliterate(converted);
        utf8.clear();
        converted.toUTF8String(utf8);
        const QString roman = QString::fromStdString(utf8);
        result += roman;
    }
    return result;
#else
    return text;
#endif
}

} // namespace caelestia::services::lyricsromanization
