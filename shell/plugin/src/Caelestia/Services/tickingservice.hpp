#pragma once

#include <qtimer.h>

#include "service.hpp"

namespace caelestia::services {

class TickingService : public Service {
    Q_OBJECT

    Q_PROPERTY(int updateInterval READ updateInterval NOTIFY updateIntervalChanged)

public:
    explicit TickingService(QObject* parent = nullptr);

    [[nodiscard]] int updateInterval() const;

signals:
    void updateIntervalChanged();

protected:
    void start() final;
    void stop() final;

    virtual void onStopped() {}

    virtual void tick() = 0;

private:
    void applyInterval(int ms);

    QTimer m_pollTimer{ this };
    int m_interval = 1000;
};

} // namespace caelestia::services
