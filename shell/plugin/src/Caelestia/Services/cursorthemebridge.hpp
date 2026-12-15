#pragma once

#include <qqmlintegration.h>

#include <QHash>
#include <QObject>
#include <QSet>
#include <QString>
#include <QVariantList>

namespace caelestia::services {

/// Lists the cursor themes installed on the system and applies the one the shell
/// wants. The shell's appearance page picks a theme per light and dark mode; this
/// bridge writes KDE's cursor settings and tells KWin and GTK apps about the change.
class CursorThemeBridge : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(QVariantList themes READ themes NOTIFY themesChanged)
    Q_PROPERTY(QString currentTheme READ currentTheme NOTIFY currentChanged)
    Q_PROPERTY(int currentSize READ currentSize NOTIFY currentChanged)

public:
    explicit CursorThemeBridge(QObject* parent = nullptr);

    [[nodiscard]] QVariantList themes() const { return m_themes; }

    [[nodiscard]] QString currentTheme() const { return m_currentTheme; }

    [[nodiscard]] int currentSize() const { return m_currentSize; }

    Q_INVOKABLE void refresh();
    Q_INVOKABLE bool apply(const QString& theme, int size);

signals:
    void themesChanged();
    void currentChanged();

private:
    void readCurrent();

    QVariantList m_themes;
    QSet<QString> m_themeNames;
    QHash<QString, QString> m_previews;
    QString m_currentTheme;
    int m_currentSize = 24;
};

} // namespace caelestia::services
