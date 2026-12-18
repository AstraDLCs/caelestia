#include "gpuprocess.hpp"

#include <utility>

namespace caelestia::services {

ManagedProcess::ManagedProcess(QString program, QStringList args, QObject* parent)
    : QObject(parent)
    , m_program(std::move(program))
    , m_args(std::move(args)) {}

ManagedProcess::~ManagedProcess() {
    stop();
}

void ManagedProcess::start() {
    if (m_process) {
        return;
    }

    auto* proc = new QProcess(this);
    proc->setStandardErrorFile(QProcess::nullDevice());

    QObject::connect(proc, &QProcess::readyReadStandardOutput, this, [this, proc] {
        if (m_process != proc) {
            return;
        }
        while (proc->canReadLine()) {
            Q_EMIT line(proc->readLine().trimmed());
        }
    });
    QObject::connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus status) {
        if (m_process != proc) {
            return;
        }
        m_process = nullptr;
        QObject::disconnect(proc, nullptr, this, nullptr);
        proc->deleteLater();
        Q_EMIT exited(status == QProcess::NormalExit, exitCode);
    });
    QObject::connect(proc, &QProcess::errorOccurred, this, [this, proc](QProcess::ProcessError err) {
        if (m_process != proc || err != QProcess::FailedToStart) {
            return;
        }
        m_process = nullptr;
        QObject::disconnect(proc, nullptr, this, nullptr);
        proc->deleteLater();
        Q_EMIT failedToStart();
    });

    m_process = proc;
    proc->start(m_program, m_args);
}

void ManagedProcess::stop() {
    if (!m_process) {
        return;
    }

    auto* proc = m_process;
    m_process = nullptr;
    QObject::disconnect(proc, nullptr, this, nullptr);
    proc->terminate();
    if (!proc->waitForFinished(200)) {
        proc->kill();
        proc->waitForFinished(200);
    }
    proc->deleteLater();
}

bool ManagedProcess::isRunning() const {
    return m_process && m_process->state() != QProcess::NotRunning;
}

} // namespace caelestia::services
