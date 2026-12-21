#pragma once

#include <qcolor.h>
#include <qobject.h>
#include <qqmlintegration.h>
#include <qvariant.h>

#include "windowroundingconfig.hpp"

class QTimer;

namespace caelestia::services {

/// Keeps the KDE-Rounded-Corners effect in step with the shell's requested state
/// over KWin's D-Bus interface. Configuration writing lives in WindowRoundingConfig.
class WindowRoundingBridge : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool available READ available NOTIFY availabilityChanged)
    Q_PROPERTY(bool loaded READ loaded NOTIFY loadedChanged)
    Q_PROPERTY(bool failed READ failed NOTIFY failedChanged)
    QML_ELEMENT
    QML_SINGLETON

public:
    explicit WindowRoundingBridge(QObject* parent = nullptr);

    [[nodiscard]] bool available() const { return m_available; }

    [[nodiscard]] bool loaded() const { return m_loaded; }

    [[nodiscard]] bool failed() const { return m_failed; }

    Q_INVOKABLE bool apply(bool enabled, int radius, const QColor& activeOutline, const QColor& inactiveOutline,
        const QVariantMap& options = {});
    Q_INVOKABLE void refresh();

signals:
    void availabilityChanged();
    void loadedChanged();
    void failedChanged();

private:
    struct AppliedState {
        bool enabled = false;
        int radius = 0;
        QColor activeOutline;
        QColor inactiveOutline;
        WindowRoundingOptions options;
    };

    void refreshAvailability();
    void setLoaded(bool loaded);
    void setFailed(bool failed);
    void requestEnable(quint64 generation);
    void loadEffect(quint64 generation);
    void failEnable();

    QTimer* m_availabilityTimer = nullptr;
    quint64 m_generation = 0;
    bool m_available = false;
    bool m_loaded = false;
    bool m_failed = false;
    bool m_loading = false;
    bool m_hasApplied = false;
    AppliedState m_applied;
};

} // namespace caelestia::services
