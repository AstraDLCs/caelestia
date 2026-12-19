#include "gpu.hpp"

#include <qprocess.h>
#include <qstring.h>
#include <qtimer.h>

#include <algorithm>
#include <array>
#include <cmath>
#include <functional>
#include <limits>
#include <utility>

#include "../Config/rootnodes.hpp"
#include "../Config/serviceconfig.hpp"
#include "gpuprobe.hpp"
#include "gpusources.hpp"
#include "sensorslib.hpp"

namespace caelestia::services {

namespace {

struct NameSource {
    QString program;
    QStringList args;
    QString (*parse)(const QByteArray&);
};

const std::array<NameSource, 2>& nameSources() {
    static const std::array<NameSource, 2> s_sources = {
        {
            NameSource{
                .program = QStringLiteral("nvidia-smi"),
                .args = { QStringLiteral("--query-gpu=name"), QStringLiteral("--format=csv,noheader") },
                .parse = &gpu::parseNvidiaName,
            },
            NameSource{
                .program = QStringLiteral("glxinfo"),
                .args = { QStringLiteral("-B") },
                .parse = &gpu::parseGlxinfoName,
            },
        },
    };
    return s_sources;
}

constexpr int kNvidiaSource = 0;

} // namespace

Gpu::Gpu(QObject* parent)
    : TickingService(parent) {
    m_hasBusyCounter = gpu::hasBusyCounter();
    m_generic = gpu::resolveGenericTarget(QString());

    const auto* svc = caelestia::config::ConfigSingleton::instance()->services();
    m_userType = parseType(svc->gpuType());
    QObject::connect(svc, &caelestia::config::ServiceConfig::gpuTypeChanged, this, [this, svc] {
        setUserType(parseType(svc->gpuType()));
    });

    m_nvidiaSource = new NvidiaUsageSource(this);
    QObject::connect(m_nvidiaSource, &NvidiaUsageSource::usage, this, [this](qreal value) {
        m_nvidiaPendingUsage = value;
    });
    QObject::connect(m_nvidiaSource, &NvidiaUsageSource::temperature, this, [this](qreal value) {
        m_nvidiaPendingTemperature = value;
    });
    QObject::connect(m_nvidiaSource, &NvidiaUsageSource::unavailable, this, [this] {
        if (m_userType == Auto) {
            setAutoType(fallbackType());
        }
    });

    QTimer::singleShot(5000, this, [this] {
        detectGpu();
    });
}

Gpu::Type Gpu::type() const {
    return m_userType == Auto ? m_autoType : m_userType;
}

Gpu::Type Gpu::userType() const {
    return m_userType;
}

Gpu::Type Gpu::autoType() const {
    return m_autoType;
}

QString Gpu::name() const {
    return m_name;
}

qreal Gpu::percentage() const {
    return m_percentage;
}

qreal Gpu::temperature() const {
    return m_temperature;
}

Gpu::Type Gpu::fallbackType() const {
    return m_hasBusyCounter || gpu::hasIntelGpu() ? Generic : None;
}

void Gpu::setUserType(Type value) {
    if (value == m_userType) {
        return;
    }
    const Type prevDerived = type();
    m_userType = value;
    Q_EMIT userTypeChanged();
    if (type() != prevDerived) {
        Q_EMIT typeChanged();
    }

    if (value == Auto) {
        detectGpu();
    } else if (value == Nvidia && m_nvidiaSource) {
        m_nvidiaSource->reset();
    }
}

void Gpu::setAutoType(Type value) {
    if (value == m_autoType) {
        return;
    }
    const Type prevDerived = type();
    m_autoType = value;
    Q_EMIT autoTypeChanged();
    if (type() != prevDerived) {
        Q_EMIT typeChanged();
    }
}

void Gpu::setName(QString value) {
    if (value == m_name) {
        return;
    }
    m_name = std::move(value);
    Q_EMIT nameChanged();
}

void Gpu::setPercentage(qreal value) {
    const bool changed = std::isnan(value) ? !std::isnan(m_percentage)
                                           : std::isnan(m_percentage) || std::abs(value - m_percentage) > 0.0001;
    if (!changed) {
        return;
    }
    m_percentage = value;
    Q_EMIT percentageChanged();
}

void Gpu::setTemperature(qreal value) {
    if (std::abs(value - m_temperature) <= 0.05) {
        return;
    }
    m_temperature = value;
    Q_EMIT temperatureChanged();
}

void Gpu::ensureXeSource() {
    if (m_xeSource && m_xeSource->slot() != m_generic.slot) {
        m_xeSource->stop();
        m_xeSource->deleteLater();
        m_xeSource = nullptr;
        m_xePendingUsage.reset();
    }
    if (!m_xeSource) {
        m_xePendingUsage.reset();
        m_xeSource = new XeUsageSource(m_generic.slot, this);
        QObject::connect(m_xeSource, &XeUsageSource::usage, this, [this](qreal value) {
            m_xePendingUsage = value;
        });
    }
}

void Gpu::stopXeSource() {
    if (m_xeSource) {
        m_xeSource->stop();
    }
}

void Gpu::onStopped() {
    stopXeSource();
    if (m_nvidiaSource) {
        m_nvidiaSource->stop();
    }
    m_xePendingUsage.reset();
    m_nvidiaPendingUsage.reset();
    m_nvidiaPendingTemperature.reset();
}

void Gpu::tick() {
    const Type t = type();
    if (t == Generic) {
        if (m_nvidiaSource) {
            m_nvidiaSource->stop();
        }
        m_nvidiaPendingUsage.reset();
        m_nvidiaPendingTemperature.reset();
        if (m_generic.xePmu) {
            ensureXeSource();
            m_xeSource->start();
            if (m_xeSource->isRunning()) {
                if (m_xePendingUsage) {
                    setPercentage(*m_xePendingUsage);
                }
            } else {
                m_xePendingUsage.reset();
                readGenericUsage();
            }
        } else {
            stopXeSource();
            m_xePendingUsage.reset();
            readGenericUsage();
        }
        readGpuTemperature();
        return;
    }

    stopXeSource();
    m_xePendingUsage.reset();
    if (t == Nvidia) {
        if (gpu::pciPowerState(m_nvidiaPciPath) == gpu::PciPower::Active) {
            if (m_nvidiaSource) {
                m_nvidiaSource->start();
                m_nvidiaSource->poll();
                if (m_nvidiaPendingUsage) {
                    setPercentage(*m_nvidiaPendingUsage);
                }
                if (m_nvidiaPendingTemperature) {
                    setTemperature(*m_nvidiaPendingTemperature);
                }
            }
        } else {
            if (m_nvidiaSource) {
                m_nvidiaSource->stop();
            }
            resetReadings();
        }
    } else {
        if (m_nvidiaSource) {
            m_nvidiaSource->stop();
        }
        resetReadings();
    }
}

void Gpu::resetReadings() {
    m_nvidiaPendingUsage.reset();
    m_nvidiaPendingTemperature.reset();
    setPercentage(0.0);
    setTemperature(0.0);
}

void Gpu::detectGpu() {
    if (m_detecting) {
        return;
    }
    m_detecting = true;
    stopXeSource();
    if (m_nvidiaSource) {
        m_nvidiaSource->reset();
    }

    runProcess(QStringLiteral("lspci"), { QStringLiteral("-Dnn") }, [this](const QByteArray& out) {
        finishLspciProbe(out);
    });
}

void Gpu::finishLspciProbe(const QByteArray& out) {
    if (out.trimmed().isEmpty()) {
        m_generic = gpu::resolveGenericTarget(QString());
        tryNameSource(0);
        return;
    }

    const QList<gpu::DisplayController> controllers = gpu::parseDisplayControllers(out);
    const gpu::DisplayController* nvidia = nullptr;
    const gpu::DisplayController* other = nullptr;
    for (const gpu::DisplayController& controller : controllers) {
        if (controller.nvidia && !nvidia) {
            nvidia = &controller;
        } else if (!controller.nvidia && !other) {
            other = &controller;
        }
    }

    m_generic = gpu::resolveGenericTarget(other ? other->slot : QString());

    if (!nvidia) {
        m_nvidiaPciPath.clear();
        setAutoType(fallbackType());
        if (other && !other->name.isEmpty()) {
            setName(other->name);
        }
        m_detecting = false;
        return;
    }

    m_nvidiaPciPath = gpu::pciDevicePath(nvidia->slot);
    if (!nvidia->name.isEmpty()) {
        setName(nvidia->name);
    }

    if (gpu::pciPowerState(m_nvidiaPciPath) == gpu::PciPower::Suspended) {
        setAutoType(Nvidia);
        m_detecting = false;
        return;
    }

    probeNvidiaCapability();
}

void Gpu::probeNvidiaCapability() {
    runProcess(QStringLiteral("nvidia-smi"),
        { QStringLiteral("--query-gpu=name"), QStringLiteral("--format=csv,noheader") }, [this](const QByteArray& out) {
            const QString name = gpu::parseNvidiaName(out);
            setAutoType(!name.isEmpty() ? Nvidia : fallbackType());
            if (!name.isEmpty()) {
                setName(name);
            }
            m_detecting = false;
        });
}

void Gpu::tryNameSource(int index) {
    const NameSource& src = nameSources().at(static_cast<std::size_t>(index));
    runProcess(src.program, src.args, [this, index, parse = src.parse](const QByteArray& out) {
        finishNameSource(index, parse(out));
    });
}

void Gpu::finishNameSource(int index, QString name) {
    if (index == kNvidiaSource) {
        setAutoType(!name.isEmpty() ? Nvidia : fallbackType());
    }

    if (!name.isEmpty()) {
        setName(std::move(name));
        m_detecting = false;
        return;
    }

    if (index + 1 < static_cast<int>(nameSources().size())) {
        tryNameSource(index + 1);
    } else {
        m_detecting = false;
    }
}

void Gpu::runProcess(const QString& program, const QStringList& args, std::function<void(const QByteArray&)> callback) {
    auto* proc = new QProcess(this);
    proc->setStandardErrorFile(QProcess::nullDevice());

    const auto finish = [proc, callback = std::move(callback)](const QByteArray& out) {
        callback(out);
        proc->deleteLater();
    };

    QObject::connect(proc, &QProcess::finished, this, [finish, proc](int, QProcess::ExitStatus status) {
        finish(status == QProcess::NormalExit ? proc->readAllStandardOutput() : QByteArray());
    });
    QObject::connect(proc, &QProcess::errorOccurred, this, [finish](QProcess::ProcessError err) {
        if (err == QProcess::FailedToStart) {
            finish(QByteArray());
        }
    });

    proc->start(program, args);
}

void Gpu::readGenericUsage() {
    qreal newPerc = std::numeric_limits<qreal>::quiet_NaN();
    if (!m_generic.card.isEmpty()) {
        if (const auto percent = gpu::cardUsagePercent(m_generic.card)) {
            newPerc = *percent / 100.0;
        }
    }

    // Frequency scaling is not utilisation: drivers without a busy counter report unknown.
    setPercentage(newPerc);
}

void Gpu::readGpuTemperature() {
    const auto t = sensorslib::gpuPciAverageTemp();
    const qreal newTemp = t.value_or(0.0);
    setTemperature(newTemp);
}

Gpu::Type Gpu::parseType(const QString& s) {
    const QString u = s.trimmed().toUpper();
    if (u.isEmpty()) {
        return Auto;
    }
    if (u == QStringLiteral("NVIDIA")) {
        return Nvidia;
    }
    if (u == QStringLiteral("GENERIC")) {
        return Generic;
    }
    return None;
}

} // namespace caelestia::services
