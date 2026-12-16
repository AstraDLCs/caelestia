#pragma once

#include <qqmlintegration.h>

#include <QObject>
#include <QSet>
#include <QString>
#include <QVariantList>

class QJSEngine;
class QQmlEngine;

namespace caelestia::services {

class CursorPreviewProvider;
class CursorThemeTest;

/// Lists the cursor themes installed on the system and applies the one the shell
/// wants. The shell's appearance page picks a theme per light and dark mode; this
/// bridge writes KDE's cursor settings and tells KWin and GTK apps about the change.
class CursorThemeBridge : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(QVariantList themes READ themes NOTIFY themesChanged)
    Q_PROPERTY(QString initialTheme READ initialTheme CONSTANT)
    Q_PROPERTY(QString currentTheme READ currentTheme NOTIFY currentChanged)
    Q_PROPERTY(int currentSize READ currentSize NOTIFY currentChanged)

public:
    static CursorThemeBridge* create(QQmlEngine* engine, QJSEngine* jsEngine);

    [[nodiscard]] QVariantList themes() const { return m_themes; }

    [[nodiscard]] QString initialTheme() const { return m_initialTheme; }

    [[nodiscard]] QString currentTheme() const { return m_currentTheme; }

    [[nodiscard]] int currentSize() const { return m_currentSize; }

    Q_INVOKABLE void refresh();
    Q_INVOKABLE bool apply(const QString& theme, int size);

signals:
    void themesChanged();
    void currentChanged();

private:
    friend class CursorThemeTest;

    explicit CursorThemeBridge(QObject* parent = nullptr, CursorPreviewProvider* previewProvider = nullptr);
    void readCurrent();
    [[nodiscard]] bool hasTheme(const QString& name);

    CursorPreviewProvider* m_previewProvider = nullptr;
    QVariantList m_themes;
    QSet<QString> m_themeNames;
    QString m_initialTheme;
    QString m_currentTheme;
    int m_currentSize = 24;
};

} // namespace caelestia::services
