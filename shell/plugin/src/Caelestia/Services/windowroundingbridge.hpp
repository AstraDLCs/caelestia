#pragma once

#include <QColor>
#include <QObject>
#include <QQmlEngine>

namespace caelestia::services {

/// Writes the KDE-Rounded-Corners effect's kwinrc settings from the shell's applied
/// palette and appearance config, and loads or unloads the effect through KWin.
class WindowRoundingBridge : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool available READ available NOTIFY availabilityChanged)
    Q_PROPERTY(bool loaded READ loaded NOTIFY loadedChanged)
    QML_ELEMENT
    QML_SINGLETON

public:
    explicit WindowRoundingBridge(QObject* parent = nullptr);

    [[nodiscard]] bool available() const;
    [[nodiscard]] bool loaded() const { return m_loaded; }

    Q_INVOKABLE bool apply(bool enabled, int radius, const QColor& activeOutline, const QColor& inactiveOutline);
    Q_INVOKABLE void refresh();

signals:
    void availabilityChanged();
    void loadedChanged();

private:
    void setLoaded(bool loaded);
    bool writeConfig(bool enabled, int radius, const QColor& activeOutline, const QColor& inactiveOutline);
    bool setPluginEnabled(bool enabled);
    bool writeDarklyRoundedCorners(bool rounded);
    bool restoreDarklyRoundedCorners();
    bool kwinEffectLoaded() const;
    bool callEffectMethod(const QString& method, bool* result = nullptr) const;
    void reconfigureKwin() const;
    void reconfigureEffect() const;
    void saveDarklyOriginal(bool original);

    bool m_available = false;
    bool m_loaded = false;
};

} // namespace caelestia::services
