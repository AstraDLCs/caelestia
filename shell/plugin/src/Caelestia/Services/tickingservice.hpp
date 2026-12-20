#pragma once

#include <qjsengine.h>
#include <qlist.h>
#include <qqmlengine.h>
#include <qqmlintegration.h>
#include <qtimer.h>

#include "service.hpp"

namespace caelestia::services {

class TickingService;

class ResourceTicker : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(int interval READ interval NOTIFY intervalChanged)

public:
    [[nodiscard]] static ResourceTicker* instance();
    [[nodiscard]] static ResourceTicker* create(QQmlEngine* engine, QJSEngine* jsEngine);

    [[nodiscard]] int interval() const;

    void attach(TickingService* service);
    void detach(TickingService* service);

signals:
    void ticked();
    void intervalChanged();

private:
    explicit ResourceTicker(QObject* parent = nullptr);

    void tick();

    QTimer m_timer{ this };
    QList<TickingService*> m_services;
    int m_interval = 1000;
};

class TickingService : public Service {
    Q_OBJECT

    Q_PROPERTY(int updateInterval READ updateInterval NOTIFY updateIntervalChanged)

public:
    explicit TickingService(QObject* parent = nullptr);
    ~TickingService() override;

    [[nodiscard]] int updateInterval() const;

signals:
    void updateIntervalChanged();

protected:
    void start() final;
    void stop() final;

    virtual void onStopped() {}

    virtual void tick() = 0;

private:
    friend class ResourceTicker;
};

} // namespace caelestia::services
