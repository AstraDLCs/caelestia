#include "cursorthemebridge.hpp"

#include <qdbusconnection.h>
#include <qdbusmessage.h>
#include <qdir.h>
#include <qfileinfo.h>
#include <qhash.h>
#include <qimage.h>
#include <qmutex.h>
#include <qprocess.h>
#include <qqmlengine.h>
#include <qquickimageprovider.h>
#include <qrect.h>
#include <qstandardpaths.h>
#include <qstringlist.h>
#include <qurl.h>
#include <qvariantmap.h>

#include <KConfig>
#include <KConfigGroup>
#include <KSharedConfig>
#include <algorithm>
#include <utility>

#ifdef CAELESTIA_HAVE_XCURSOR
#include <X11/Xcursor/Xcursor.h>
#endif

namespace caelestia::services {

namespace {

constexpr int kPreviewSize = 64;

struct ThemeMetadata {
    bool hidden = false;
    QString name;
};

QStringList searchPaths() {
    QStringList paths;
    const QString env = qEnvironmentVariable("XCURSOR_PATH");
    if (!env.isEmpty())
        paths = env.split(QLatin1Char(':'), Qt::SkipEmptyParts);
    else
        paths << QDir::homePath() + QStringLiteral("/.local/share/icons")
              << QDir::homePath() + QStringLiteral("/.icons");

    for (const QString& location : QStandardPaths::standardLocations(QStandardPaths::GenericDataLocation))
        paths << location + QStringLiteral("/icons");

    paths << QStringLiteral("/usr/share/icons") << QStringLiteral("/usr/share/pixmaps")
          << QStringLiteral("/usr/X11R6/lib/X11/icons");
    paths.removeDuplicates();
    return paths;
}

ThemeMetadata readThemeMetadata(const QString& path) {
    const QString indexPath = path + QStringLiteral("/index.theme");
    if (!QFileInfo::exists(indexPath))
        return {};

    KConfig config(indexPath, KConfig::SimpleConfig);
    const KConfigGroup group(&config, QStringLiteral("Icon Theme"));
    return {
        .hidden = group.readEntry("Hidden", false),
        .name = group.readEntry("Name", QString()).trimmed(),
    };
}

QStringList previewCursorNames() {
    return { QStringLiteral("left_ptr"), QStringLiteral("default"), QStringLiteral("arrow") };
}

// Crop the transparent border so every theme's arrow fills the same box in the menu.
QImage trimPreview(QImage image) {
    if (image.isNull())
        return {};

    image = image.convertToFormat(QImage::Format_ARGB32_Premultiplied);

    int left = image.width();
    int top = image.height();
    int right = -1;
    int bottom = -1;

    for (int y = 0; y < image.height(); ++y) {
        const auto* line = reinterpret_cast<const QRgb*>(image.constScanLine(y));
        for (int x = 0; x < image.width(); ++x) {
            if (qAlpha(line[x]) <= 8)
                continue;
            left = std::min(left, x);
            top = std::min(top, y);
            right = std::max(right, x);
            bottom = std::max(bottom, y);
        }
    }

    if (right < left)
        return {};

    QImage cropped = image.copy(QRect(left, top, right - left + 1, bottom - top + 1));
    if (cropped.width() > kPreviewSize || cropped.height() > kPreviewSize)
        cropped = cropped.scaled(kPreviewSize, kPreviewSize, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    return cropped;
}

QImage scalablePreview(const QString& themePath) {
    const QDir scalable(themePath + QStringLiteral("/cursors_scalable"));
    if (!scalable.exists())
        return {};

    for (const QString& name : previewCursorNames()) {
        const QFileInfo entry(scalable.absoluteFilePath(name));
        if (!entry.exists())
            continue;

        QStringList candidates;
        if (entry.isDir()) {
            const QDir dir(entry.absoluteFilePath());
            for (const QString& file :
                dir.entryList({ QStringLiteral("*.svg") }, QDir::Files | QDir::Readable, QDir::Name))
                candidates.append(dir.absoluteFilePath(file));
        } else if (entry.isFile()) {
            candidates.append(entry.absoluteFilePath());
        }

        for (const QString& candidate : candidates) {
            QImage image(candidate);
            if (!image.isNull())
                return image;
        }
    }

    return {};
}

QImage xcursorPreview(const QString& themePath) {
#ifdef CAELESTIA_HAVE_XCURSOR
    const QDir cursors(themePath + QStringLiteral("/cursors"));
    if (!cursors.exists())
        return {};

    for (const QString& name : previewCursorNames()) {
        const QString file = cursors.absoluteFilePath(name);
        if (!QFileInfo::exists(file))
            continue;

        XcursorImage* xcursor = XcursorFilenameLoadImage(QFile::encodeName(file).constData(), kPreviewSize);
        if (!xcursor)
            continue;

        const QImage image(reinterpret_cast<uchar*>(xcursor->pixels), static_cast<int>(xcursor->width),
            static_cast<int>(xcursor->height), QImage::Format_ARGB32_Premultiplied);
        QImage copy = image.copy();
        XcursorImageDestroy(xcursor);
        if (!copy.isNull())
            return copy;
    }
#else
    Q_UNUSED(themePath)
#endif

    return {};
}

QImage renderThemePreview(const QString& themePath, const QSize& requestedSize) {
    QImage image = trimPreview(scalablePreview(themePath));
    if (image.isNull())
        image = trimPreview(xcursorPreview(themePath));
    if (image.isNull())
        return {};

    if (requestedSize.isValid() && !requestedSize.isEmpty())
        image = image.scaled(requestedSize, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    return image;
}

} // namespace

class CursorPreviewProvider : public QQuickImageProvider {
public:
    CursorPreviewProvider()
        : QQuickImageProvider(QQuickImageProvider::Image, QQmlImageProviderBase::ForceAsynchronousImageLoading) {}

    void setThemePaths(QHash<QString, QString> paths) {
        const QMutexLocker lock(&m_mutex);
        m_themePaths = std::move(paths);
    }

    QImage requestImage(const QString& id, QSize* size, const QSize& requestedSize) override {
        const QString themeName = QUrl::fromPercentEncoding(id.toUtf8());
        QString themePath;
        {
            const QMutexLocker lock(&m_mutex);
            themePath = m_themePaths.value(themeName);
        }
        if (themePath.isEmpty())
            return {};

        QImage image = renderThemePreview(themePath, requestedSize);
        if (size)
            *size = image.size();
        return image;
    }

private:
    QMutex m_mutex;
    QHash<QString, QString> m_themePaths;
};

CursorThemeBridge::CursorThemeBridge(QObject* parent, CursorPreviewProvider* previewProvider)
    : QObject(parent)
    , m_previewProvider(previewProvider) {
    readCurrent();
    m_initialTheme = m_currentTheme;
}

CursorThemeBridge* CursorThemeBridge::create(QQmlEngine* engine, QJSEngine* jsEngine) {
    Q_UNUSED(jsEngine)
    auto* provider = new CursorPreviewProvider();
    engine->addImageProvider(QStringLiteral("cursor-preview"), provider);
    return new CursorThemeBridge(engine, provider);
}

void CursorThemeBridge::refresh() {
    QSet<QString> names;
    QHash<QString, QString> themePaths;

    struct ThemeEntry {
        QString label;
        QString name;
    };

    QList<ThemeEntry> found;

    for (const QString& path : searchPaths()) {
        const QDir dir(path);
        if (!dir.exists())
            continue;

        const QFileInfoList entries = dir.entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
        for (const QFileInfo& entry : entries) {
            const QString name = entry.fileName();
            if (names.contains(name))
                continue;

            const QDir themeDir(entry.absoluteFilePath());
            if (!themeDir.exists(QStringLiteral("cursors")) && !themeDir.exists(QStringLiteral("cursors_scalable")))
                continue;

            const QString themePath = entry.absoluteFilePath();
            const ThemeMetadata meta = readThemeMetadata(themePath);
            if (meta.hidden)
                continue;

            names.insert(name);
            themePaths.insert(name, themePath);

            const QString label = meta.name.isEmpty() ? name : meta.name;
            found.append({ .label = label, .name = name });
        }
    }

    std::ranges::sort(found, [](const ThemeEntry& a, const ThemeEntry& b) {
        const int cmp = QString::localeAwareCompare(a.label, b.label);
        return cmp != 0 ? cmp < 0 : a.name < b.name;
    });

    if (m_previewProvider)
        m_previewProvider->setThemePaths(std::move(themePaths));

    QVariantList themes;
    themes.reserve(found.size());
    for (const ThemeEntry& theme : found) {
        themes.append(QVariantMap{
            { QStringLiteral("label"), theme.label },
            { QStringLiteral("value"), theme.name },
            {
                QStringLiteral("preview"),
                QStringLiteral("image://cursor-preview/") + QString::fromLatin1(QUrl::toPercentEncoding(theme.name)),
            },
        });
    }

    m_themeNames = std::move(names);
    if (themes == m_themes)
        return;

    m_themes = themes;
    emit themesChanged();
}

bool CursorThemeBridge::hasTheme(const QString& name) {
    if (m_themeNames.contains(name))
        return true;

    for (const QString& path : searchPaths()) {
        const QDir dir(path);
        const QString themePath = dir.filePath(name);
        const QFileInfo info(themePath);
        if (!info.isDir())
            continue;

        const QDir themeDir(themePath);
        if (!themeDir.exists(QStringLiteral("cursors")) && !themeDir.exists(QStringLiteral("cursors_scalable")))
            continue;

        if (readThemeMetadata(themePath).hidden)
            return false;

        m_themeNames.insert(name);
        return true;
    }

    return false;
}

void CursorThemeBridge::readCurrent() {
    auto config = KSharedConfig::openConfig(QStringLiteral("kcminputrc"), KConfig::NoGlobals);
    config->reparseConfiguration();
    const KConfigGroup mouse = config->group(QStringLiteral("Mouse"));

    const QString theme = mouse.readEntry(QStringLiteral("cursorTheme"), QStringLiteral("default"));
    const int size = mouse.readEntry(QStringLiteral("cursorSize"), 24);

    if (theme == m_currentTheme && size == m_currentSize)
        return;

    m_currentTheme = theme;
    m_currentSize = size;
    emit currentChanged();
}

bool CursorThemeBridge::apply(const QString& theme, int size) {
    const QString name = theme.trimmed();
    if (name.isEmpty() || !hasTheme(name))
        return false;

    const int clamped = qBound(16, size, 128);
    auto config = KSharedConfig::openConfig(QStringLiteral("kcminputrc"), KConfig::NoGlobals);
    KConfigGroup mouse = config->group(QStringLiteral("Mouse"));

    bool changed = false;
    if (mouse.readEntry(QStringLiteral("cursorTheme"), QString()) != name) {
        mouse.writeEntry(QStringLiteral("cursorTheme"), name);
        changed = true;
    }
    if (mouse.readEntry(QStringLiteral("cursorSize"), 0) != clamped) {
        mouse.writeEntry(QStringLiteral("cursorSize"), clamped);
        changed = true;
    }

    if (changed) {
#if KCONFIG_VERSION_MAJOR > 6 || (KCONFIG_VERSION_MAJOR == 6 && KCONFIG_VERSION_MINOR >= 33)
        config->syncNow();
#else
        config->sync();
#endif

        // This is what plasma-apply-cursortheme announces after saving the same keys. KWin
        // reloads its cursors on it, and running instances pick it up without a relogin.
        QDBusMessage message = QDBusMessage::createSignal(QStringLiteral("/KGlobalSettings"),
            QStringLiteral("org.kde.KGlobalSettings"), QStringLiteral("notifyChange"));
        message.setArguments({ 5, 0 }); // GlobalChangeType::CursorChanged
        QDBusConnection::sessionBus().send(message);

        // GTK applications read their cursor from GSettings rather than from kcminputrc.
        QProcess::startDetached(QStringLiteral("gsettings"), {
                                                                 QStringLiteral("set"),
                                                                 QStringLiteral("org.gnome.desktop.interface"),
                                                                 QStringLiteral("cursor-theme"),
                                                                 name,
                                                             });
        QProcess::startDetached(QStringLiteral("gsettings"), {
                                                                 QStringLiteral("set"),
                                                                 QStringLiteral("org.gnome.desktop.interface"),
                                                                 QStringLiteral("cursor-size"),
                                                                 QString::number(clamped),
                                                             });
    }

    if (name != m_currentTheme || clamped != m_currentSize) {
        m_currentTheme = name;
        m_currentSize = clamped;
        emit currentChanged();
    }

    return true;
}

} // namespace caelestia::services
