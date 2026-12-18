#include "processreader.hpp"

#include <qdir.h>
#include <qfile.h>
#include <qthread.h>
#include <qvariantmap.h>
#include <unistd.h>

namespace caelestia::services {

ProcessReader::ProcessReader(QObject* parent)
    : QObject(parent) {
    m_cores = qMax(1, QThread::idealThreadCount());
}

QVariantList ProcessReader::all() const {
    return m_all;
}

int ProcessReader::cores() const {
    return m_cores;
}

void ProcessReader::sample() {
    const qint64 elapsedMs = m_timer.isValid() ? m_timer.restart() : (m_timer.start(), 0);
    const long hz = ::sysconf(_SC_CLK_TCK);
    const double elapsedSec = static_cast<double>(elapsedMs) / 1000.0;
    const uid_t uid = ::getuid();

    const QStringList entries = QDir(QStringLiteral("/proc")).entryList(QDir::Dirs | QDir::NoDotAndDotDot);
    QHash<int, quint64> currTicks;
    QVariantList result;
    result.reserve(entries.size());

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
        if (name == QStringLiteral("top"))
            continue;

        const QList<QByteArray> rest = stat.mid(close + 1).trimmed().split(' ');
        if (rest.size() < 13)
            continue;

        const quint64 ticks = rest[11].toULongLong() + rest[12].toULongLong();
        currTicks.insert(pid, ticks);

        QFile statusFile(QStringLiteral("/proc/%1/status").arg(pid));
        if (!statusFile.open(QIODevice::ReadOnly))
            continue;
        const QByteArray status = statusFile.readAll();
        statusFile.close();

        qint64 rssKb = 0;
        uid_t owner = static_cast<uid_t>(-1);
        for (const QByteArray& line : status.split('\n')) {
            if (line.startsWith("VmRSS:")) {
                rssKb = line.mid(6).trimmed().split(' ').value(0).toLongLong();
            } else if (line.startsWith("Uid:")) {
                owner = static_cast<uid_t>(line.mid(4).trimmed().split(' ').value(0).toULongLong());
            }
        }
        if (rssKb <= 0)
            continue;

        double cpu = 0.0;
        if (elapsedSec > 0.0 && hz > 0) {
            const auto prev = m_prevTicks.constFind(pid);
            if (prev != m_prevTicks.cend() && ticks >= prev.value()) {
                const double deltaTicks = static_cast<double>(ticks - prev.value());
                cpu = deltaTicks / static_cast<double>(hz) / elapsedSec / static_cast<double>(m_cores);
            }
        }

        QVariantMap item;
        item.insert(QStringLiteral("pid"), pid);
        item.insert(QStringLiteral("name"), name);
        item.insert(QStringLiteral("cpu"), cpu);
        item.insert(QStringLiteral("mem"), static_cast<double>(rssKb));
        item.insert(QStringLiteral("own"), owner == uid);
        result.append(QVariant::fromValue(item));
    }

    m_prevTicks = currTicks;
    m_all = result;
    emit allChanged();
}

} // namespace caelestia::services