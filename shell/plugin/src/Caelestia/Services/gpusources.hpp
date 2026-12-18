#pragma once

#include <qobject.h>
#include <qstring.h>
#include <qtimer.h>

#include "gpuprobe.hpp"

namespace caelestia::services {

class ManagedProcess;

class XeUsageSource : public QObject {
    Q_OBJECT

public:
    explicit XeUsageSource(QString slot, QObject* parent = nullptr);
    ~XeUsageSource() override;

    void start();
    void stop();
    [[nodiscard]] bool isRunning() const;
    [[nodiscard]] const QString& slot() const;

signals:
    void usage(qreal value);

private:
    void tryStart();
    void scheduleRetry();
    void handleFailure(ManagedProcess* proc);

    QString m_slot;
    QTimer m_retryTimer{ this };
    ManagedProcess* m_process = nullptr;
    int m_failures = 0;
    bool m_active = false;
};

class NvidiaUsageSource : public QObject {
    Q_OBJECT

public:
    explicit NvidiaUsageSource(QObject* parent = nullptr);
    ~NvidiaUsageSource() override;

    void start();
    void stop();
    void poll();
    void reset();

signals:
    void usage(qreal value);
    void temperature(qreal value);
    void unavailable();

private:
    void startDmon();
    void pollLegacy();
    void handleDmonFailure(ManagedProcess* proc);
    void handleLegacyFailure(ManagedProcess* proc);
    void scheduleDmonRetry();
    void stopDmon();
    void stopQuery();
    void switchToLegacy();

    gpu::NvidiaDmonParser m_parser;
    QTimer m_retryTimer{ this };
    ManagedProcess* m_dmon = nullptr;
    ManagedProcess* m_query = nullptr;
    bool m_active = false;
    bool m_legacy = false;
    bool m_dmonSawSample = false;
    bool m_queryValid = false;
    int m_dmonFailures = 0;
    int m_emptyDmonStarts = 0;
    int m_invalidSamples = 0;
    int m_legacyFailures = 0;
};

} // namespace caelestia::services
