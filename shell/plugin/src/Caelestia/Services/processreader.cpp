#include "processreader.hpp"

#include <qdir.h>
#include <qfile.h>
#include <qthread.h>
#include <qtypes.h>

#include <sys/stat.h>
#include <unistd.h>

#include <algorithm>
#include <csignal>

namespace caelestia::services {

ProcessModel::ProcessModel(QObject* parent)
    : QAbstractListModel(parent) {}

int ProcessModel::rowCount(const QModelIndex& parent) const {
    return parent.isValid() ? 0 : static_cast<int>(m_entries.size());
}

QVariant ProcessModel::data(const QModelIndex& index, int role) const {
    if (!index.isValid() || index.row() < 0 || index.row() >= m_entries.size())
        return {};

    const auto& entry = m_entries.at(index.row());
    switch (role) {
    case PidRole:
        return entry.pid;
    case NameRole:
        return entry.name;
    case CpuRole:
        return entry.cpu;
    case MemoryRole:
        return entry.memory;
    case OwnRole:
        return entry.own;
    default:
        return {};
    }
}

QHash<int, QByteArray> ProcessModel::roleNames() const {
    return {
        { PidRole, "pid" },
        { NameRole, "name" },
        { CpuRole, "cpu" },
        { MemoryRole, "mem" },
        { OwnRole, "own" },
    };
}

void ProcessModel::setEntries(QVector<Entry> entries) {
    beginResetModel();
    m_entries = std::move(entries);
    endResetModel();
}

ProcessReader::ProcessReader(QObject* parent)
    : TickingService(parent)
    , m_model(new ProcessModel(this)) {
    m_cores = qMax(1, QThread::idealThreadCount());
}

QAbstractListModel* ProcessReader::model() const {
    return m_model;
}

int ProcessReader::cores() const {
    return m_cores;
}

QString ProcessReader::sortBy() const {
    return m_sortBy;
}

void ProcessReader::setSortBy(const QString& sortBy) {
    const QString normalized = sortBy == QLatin1String("memory") ? QStringLiteral("memory") : QStringLiteral("cpu");
    if (m_sortBy == normalized)
        return;
    m_sortBy = normalized;
    emit sortByChanged();
    rebuildModel();
}

int ProcessReader::count() const {
    return m_count;
}

void ProcessReader::setCount(int count) {
    count = qMax(1, count);
    if (m_count == count)
        return;
    m_count = count;
    emit countChanged();
    rebuildModel();
}

bool ProcessReader::empty() const {
    return m_model->rowCount() == 0;
}

qreal ProcessReader::maxCpu() const {
    return m_maxCpu;
}

qreal ProcessReader::maxMemory() const {
    return m_maxMemory;
}

bool ProcessReader::kill(int pid) { // NOLINT(readability-convert-member-functions-to-static): QML invokable
    if (pid <= 0)
        return false;
    return ::kill(pid, SIGTERM) == 0;
}

void ProcessReader::tick() {
    const qint64 resetAfter = qMax<qint64>(static_cast<qint64>(updateInterval()) * 4, 5000);
    if (!m_hasBaseline || !m_sampleTimer.isValid() || m_sampleTimer.elapsed() > resetAfter) {
        resetBaseline();
        return;
    }

    const qreal elapsedSec = static_cast<qreal>(m_sampleTimer.restart()) / 1000.0;
    Sample sample = collectSample(elapsedSec);
    m_previousTicks = std::move(sample.ticks);
    m_entries = std::move(sample.entries);
    rebuildModel();
}

void ProcessReader::resetBaseline() {
    Sample baseline = collectSample(0.0);
    m_previousTicks = std::move(baseline.ticks);
    m_entries.clear();
    m_hasBaseline = true;
    m_sampleTimer.start();
    rebuildModel();
}

void ProcessReader::rebuildModel() {
    const bool byMemory = m_sortBy == QLatin1String("memory");
    if (m_entries.size() > 1) {
        std::ranges::sort(m_entries, [byMemory](const auto& a, const auto& b) {
            const qreal aValue = byMemory ? a.memory : a.cpu;
            const qreal bValue = byMemory ? b.memory : b.cpu;
            if (aValue > bValue)
                return true;
            if (aValue < bValue)
                return false;
            return a.pid < b.pid;
        });
    }

    const int limit = qMin(qMax(1, m_count), static_cast<int>(m_entries.size()));
    QVector<ProcessModel::Entry> visible;
    visible.reserve(limit);
    qreal maxCpu = 0.0;
    qreal maxMemory = 0.0;
    for (int i = 0; i < limit; ++i) {
        const auto& entry = m_entries.at(i);
        visible.append(entry);
        maxCpu = qMax(maxCpu, entry.cpu);
        maxMemory = qMax(maxMemory, entry.memory);
    }

    m_model->setEntries(std::move(visible));
    m_maxCpu = maxCpu;
    m_maxMemory = maxMemory;
    emit processesChanged();
}

ProcessReader::Sample ProcessReader::collectSample(qreal elapsedSec) const {
    Sample sample;
    const long hz = ::sysconf(_SC_CLK_TCK);
    const long pageSize = ::sysconf(_SC_PAGESIZE);
    const uid_t uid = ::getuid();
    const QStringList entries = QDir(QStringLiteral("/proc")).entryList(QDir::Dirs | QDir::NoDotAndDotDot);
    sample.entries.reserve(entries.size());
    sample.ticks.reserve(entries.size());

    for (const QString& entry : entries) {
        bool ok = false;
        const int pid = entry.toInt(&ok);
        if (!ok || pid <= 0)
            continue;

        QFile statFile(QStringLiteral("/proc/%1/stat").arg(pid));
        if (!statFile.open(QIODevice::ReadOnly))
            continue;
        const QByteArray stat = statFile.readAll();
        statFile.close();

        const qsizetype open = stat.indexOf('(');
        const qsizetype close = stat.lastIndexOf(')');
        if (open < 0 || close <= open)
            continue;

        const QString name = QString::fromUtf8(stat.mid(open + 1, close - open - 1));
        const QList<QByteArray> rest = stat.mid(close + 1).trimmed().split(' ');
        if (rest.size() < 22)
            continue;

        const quint64 ticks = rest[11].toULongLong() + rest[12].toULongLong();
        const quint64 startTime = rest[19].toULongLong();
        const qint64 rssPages = rest[21].toLongLong();
        sample.ticks.insert(pid, { .total = ticks, .startTime = startTime });
        if (rssPages <= 0)
            continue;

        struct stat procStat{};
        const QByteArray procPath = QStringLiteral("/proc/%1").arg(pid).toLatin1();
        if (::stat(procPath.constData(), &procStat) != 0)
            continue;

        double cpu = 0.0;
        if (elapsedSec > 0.0 && hz > 0) {
            const auto prev = m_previousTicks.constFind(pid);
            if (prev != m_previousTicks.cend() && prev->startTime == startTime && ticks >= prev->total) {
                const auto deltaTicks = static_cast<double>(ticks - prev->total);
                cpu = deltaTicks / static_cast<double>(hz) / elapsedSec / static_cast<double>(m_cores);
            }
        }

        const qreal memory = pageSize > 0 ? static_cast<qreal>(rssPages) * static_cast<qreal>(pageSize) / 1024.0 : 0.0;
        sample.entries.append(
            { .pid = pid, .name = name, .cpu = cpu, .memory = memory, .own = procStat.st_uid == uid });
    }

    return sample;
}

} // namespace caelestia::services
