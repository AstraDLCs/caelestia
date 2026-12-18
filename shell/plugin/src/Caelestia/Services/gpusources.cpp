#include "gpusources.hpp"

#include <algorithm>
#include <utility>

#include "gpuprocess.hpp"

namespace caelestia::services {

namespace {

int retryDelayMs(int failures) {
    const auto shift = static_cast<unsigned>(std::min(failures, 5));
    return static_cast<int>(1000U * (1U << shift));
}

} // namespace

XeUsageSource::XeUsageSource(QString slot, QObject* parent)
    : QObject(parent)
    , m_slot(std::move(slot)) {
    m_retryTimer.setSingleShot(true);
    QObject::connect(&m_retryTimer, &QTimer::timeout, this, &XeUsageSource::tryStart);
}

XeUsageSource::~XeUsageSource() {
    stop();
}

void XeUsageSource::start() {
    if (m_active) {
        return;
    }
    m_active = true;
    m_failures = 0;
    tryStart();
}

void XeUsageSource::stop() {
    m_active = false;
    m_retryTimer.stop();
    m_failures = 0;
    if (m_process) {
        auto* proc = m_process;
        m_process = nullptr;
        QObject::disconnect(proc, nullptr, this, nullptr);
        proc->stop();
        proc->deleteLater();
    }
}

bool XeUsageSource::isRunning() const {
    return m_process && m_process->isRunning();
}

const QString& XeUsageSource::slot() const {
    return m_slot;
}

void XeUsageSource::tryStart() {
    if (!m_active || m_process) {
        return;
    }

    const QString program = gpu::xeHelperExecutable();
    if (program.isEmpty()) {
        scheduleRetry();
        return;
    }

    QStringList args;
    if (!m_slot.isEmpty()) {
        args << m_slot;
    }

    auto* proc = new ManagedProcess(program, args, this);
    QObject::connect(proc, &ManagedProcess::line, this, [this, proc](const QByteArray& line) {
        if (proc != m_process) {
            return;
        }
        bool ok = false;
        const int value = QString::fromLatin1(line).trimmed().toInt(&ok);
        if (!ok) {
            return;
        }
        m_failures = 0;
        Q_EMIT usage(std::clamp(value, 0, 100) / 100.0);
    });
    QObject::connect(proc, &ManagedProcess::exited, this, [this, proc](bool, int) {
        handleFailure(proc);
    });
    QObject::connect(proc, &ManagedProcess::failedToStart, this, [this, proc] {
        handleFailure(proc);
    });

    m_process = proc;
    proc->start();
}

void XeUsageSource::scheduleRetry() {
    if (!m_active) {
        return;
    }
    const int delay = retryDelayMs(m_failures);
    ++m_failures;
    m_retryTimer.start(delay);
}

void XeUsageSource::handleFailure(ManagedProcess* proc) {
    if (proc != m_process) {
        return;
    }
    m_process = nullptr;
    proc->deleteLater();
    scheduleRetry();
}

NvidiaUsageSource::NvidiaUsageSource(QObject* parent)
    : QObject(parent) {
    m_retryTimer.setSingleShot(true);
    QObject::connect(&m_retryTimer, &QTimer::timeout, this, [this] {
        if (m_active && !m_legacy) {
            startDmon();
        }
    });
}

NvidiaUsageSource::~NvidiaUsageSource() {
    stop();
}

void NvidiaUsageSource::start() {
    if (m_active) {
        return;
    }
    m_active = true;
    m_dmonFailures = 0;
    m_emptyDmonStarts = 0;
    m_invalidSamples = 0;
    m_legacyFailures = 0;
    if (!m_legacy) {
        startDmon();
    } else {
        pollLegacy();
    }
}

void NvidiaUsageSource::stop() {
    m_active = false;
    m_retryTimer.stop();
    stopDmon();
    stopQuery();
    m_dmonFailures = 0;
    m_emptyDmonStarts = 0;
    m_invalidSamples = 0;
    m_legacyFailures = 0;
    m_dmonSawSample = false;
    m_queryValid = false;
}

void NvidiaUsageSource::reset() {
    stop();
    m_legacy = false;
    m_parser = gpu::NvidiaDmonParser{};
}

void NvidiaUsageSource::poll() {
    if (!m_active || !m_legacy || m_query) {
        return;
    }
    pollLegacy();
}

void NvidiaUsageSource::startDmon() {
    if (!m_active || m_legacy || m_dmon) {
        return;
    }

    m_parser = gpu::NvidiaDmonParser{};
    m_dmonSawSample = false;
    m_invalidSamples = 0;

    auto* proc = new ManagedProcess(QStringLiteral("nvidia-smi"),
        {
            QStringLiteral("dmon"),
            QStringLiteral("-d"),
            QStringLiteral("1"),
            QStringLiteral("-s"),
            QStringLiteral("pucm"),
        },
        this);
    QObject::connect(proc, &ManagedProcess::line, this, [this, proc](const QByteArray& line) {
        if (proc != m_dmon) {
            return;
        }
        if (const auto sample = m_parser.feed(line)) {
            m_dmonSawSample = true;
            m_emptyDmonStarts = 0;
            m_invalidSamples = 0;
            m_dmonFailures = 0;
            Q_EMIT usage(sample->usage);
            if (sample->temperature >= 0.0) {
                Q_EMIT temperature(sample->temperature);
            }
            return;
        }
        if (!line.startsWith(u'#') && m_parser.ready() && ++m_invalidSamples >= 3) {
            QMetaObject::invokeMethod(
                this,
                [this, proc] {
                    if (proc == m_dmon) {
                        switchToLegacy();
                    }
                },
                Qt::QueuedConnection);
        }
    });
    QObject::connect(proc, &ManagedProcess::exited, this, [this, proc](bool, int) {
        handleDmonFailure(proc);
    });
    QObject::connect(proc, &ManagedProcess::failedToStart, this, [this, proc] {
        handleDmonFailure(proc);
    });

    m_dmon = proc;
    proc->start();
}

void NvidiaUsageSource::scheduleDmonRetry() {
    if (!m_active || m_legacy) {
        return;
    }
    const int delay = retryDelayMs(m_dmonFailures);
    ++m_dmonFailures;
    m_retryTimer.start(delay);
}

void NvidiaUsageSource::handleDmonFailure(ManagedProcess* proc) {
    if (proc != m_dmon) {
        return;
    }
    m_dmon = nullptr;
    proc->deleteLater();
    if (!m_active || m_legacy) {
        return;
    }
    if (!m_dmonSawSample && ++m_emptyDmonStarts >= 2) {
        switchToLegacy();
        return;
    }
    scheduleDmonRetry();
}

void NvidiaUsageSource::switchToLegacy() {
    if (m_legacy) {
        return;
    }
    m_legacy = true;
    m_retryTimer.stop();
    stopDmon();
    m_invalidSamples = 0;
    m_emptyDmonStarts = 0;
    if (m_active) {
        pollLegacy();
    }
}

void NvidiaUsageSource::pollLegacy() {
    if (!m_active || !m_legacy || m_query) {
        return;
    }

    m_queryValid = false;
    auto* proc = new ManagedProcess(QStringLiteral("nvidia-smi"),
        {
            QStringLiteral("--query-gpu=utilization.gpu,temperature.gpu"),
            QStringLiteral("--format=csv,noheader,nounits"),
        },
        this);
    QObject::connect(proc, &ManagedProcess::line, this, [this, proc](const QByteArray& line) {
        if (proc != m_query || m_queryValid) {
            return;
        }
        const QList<QByteArray> parts = line.trimmed().split(',');
        if (parts.size() < 2) {
            return;
        }
        bool usageOk = false;
        bool tempOk = false;
        const qreal usage = parts.at(0).trimmed().toDouble(&usageOk) / 100.0;
        const qreal temp = parts.at(1).trimmed().toDouble(&tempOk);
        if (!usageOk) {
            return;
        }
        m_queryValid = true;
        m_legacyFailures = 0;
        Q_EMIT this->usage(std::clamp(usage, 0.0, 1.0));
        if (tempOk) {
            Q_EMIT temperature(temp);
        }
    });
    QObject::connect(proc, &ManagedProcess::exited, this, [this, proc](bool, int) {
        handleLegacyFailure(proc);
    });
    QObject::connect(proc, &ManagedProcess::failedToStart, this, [this, proc] {
        handleLegacyFailure(proc);
    });

    m_query = proc;
    proc->start();
}

void NvidiaUsageSource::handleLegacyFailure(ManagedProcess* proc) {
    if (proc != m_query) {
        return;
    }
    m_query = nullptr;
    proc->deleteLater();
    if (!m_active || !m_legacy || m_queryValid) {
        return;
    }
    if (++m_legacyFailures >= 2) {
        m_legacyFailures = 0;
        Q_EMIT unavailable();
    }
}

void NvidiaUsageSource::stopDmon() {
    if (!m_dmon) {
        return;
    }
    auto* proc = m_dmon;
    m_dmon = nullptr;
    QObject::disconnect(proc, nullptr, this, nullptr);
    proc->stop();
    proc->deleteLater();
}

void NvidiaUsageSource::stopQuery() {
    if (!m_query) {
        return;
    }
    auto* proc = m_query;
    m_query = nullptr;
    QObject::disconnect(proc, nullptr, this, nullptr);
    proc->stop();
    proc->deleteLater();
}

} // namespace caelestia::services
