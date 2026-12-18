#include "gpuprobe.hpp"

#include <qdir.h>
#include <qdiriterator.h>
#include <qfile.h>
#include <qfileinfo.h>
#include <qregularexpression.h>
#include <qstandardpaths.h>

#include <algorithm>

namespace caelestia::services::gpu {

namespace {

QStringList xeFrequencyDirs() {
    static const QStringList s_dirs = [] {
        static const QRegularExpression s_cardRe(QStringLiteral("^card\\d+$"));
        QStringList out;
        QDirIterator cards(QStringLiteral("/sys/class/drm"), QDir::Dirs | QDir::NoDotAndDotDot);
        while (cards.hasNext()) {
            const QString card = cards.next();
            if (!s_cardRe.match(cards.fileName()).hasMatch()) {
                continue;
            }
            const QDir device(card + QStringLiteral("/device"));
            const QStringList tiles = device.entryList({ QStringLiteral("tile*") }, QDir::Dirs | QDir::NoDotAndDotDot);
            for (const QString& tile : tiles) {
                const QDir tileDir(device.filePath(tile));
                const QStringList gts = tileDir.entryList({ QStringLiteral("gt*") }, QDir::Dirs | QDir::NoDotAndDotDot);
                for (const QString& gt : gts) {
                    const QDir gtDir(tileDir.filePath(gt));
                    const QStringList freqs =
                        gtDir.entryList({ QStringLiteral("freq*") }, QDir::Dirs | QDir::NoDotAndDotDot);
                    for (const QString& freq : freqs) {
                        const QString freqDir = gtDir.filePath(freq);
                        if (QFile::exists(freqDir + QStringLiteral("/cur_freq")) &&
                            QFile::exists(freqDir + QStringLiteral("/max_freq"))) {
                            out << freqDir;
                        }
                    }
                }
            }
        }
        return out;
    }();
    return s_dirs;
}

std::optional<qreal> readNumberFile(const QString& path) {
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return std::nullopt;
    }
    bool ok = false;
    const qreal value = file.readAll().trimmed().toDouble(&ok);
    if (!ok) {
        return std::nullopt;
    }
    return value;
}

std::optional<qreal> maxEngineBusyPercent(const QString& card) {
    std::optional<qreal> best;
    QDirIterator engines(QStringLiteral("/sys/class/drm/%1/engines").arg(card), QDir::Dirs | QDir::NoDotAndDotDot);
    while (engines.hasNext()) {
        const auto value = readNumberFile(engines.next() + QStringLiteral("/busy_percent"));
        if (value && (!best || *value > *best)) {
            best = value;
        }
    }
    return best;
}

} // namespace

QString cleanName(QString s) {
    static const QRegularExpression s_noise(
        QStringLiteral("\\(R\\)|\\(TM\\)|Graphics"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression s_spaces(QStringLiteral("\\s+"));
    s.replace(s_noise, QString());
    s.replace(s_spaces, QStringLiteral(" "));
    return s.trimmed();
}

QString parseNvidiaName(const QByteArray& out) {
    const QString first = QString::fromUtf8(out).split(u'\n').value(0).trimmed();
    return first.isEmpty() ? QString() : cleanName(first);
}

QString parseGlxinfoName(const QByteArray& out) {
    const QStringList lines = QString::fromUtf8(out).split(u'\n');
    for (const QString& line : lines) {
        const qsizetype idx = line.indexOf(QStringLiteral("Device:"));
        if (idx < 0) {
            continue;
        }

        QString rest = line.mid(idx + 7);
        const qsizetype paren = rest.indexOf(u'(');
        if (paren >= 0) {
            rest = rest.left(paren);
        }

        const QString cleaned = cleanName(rest);
        if (!cleaned.isEmpty()) {
            return cleaned;
        }
    }

    return {};
}

QString parseLspciName(const QByteArray& out) {
    const QString line = QString::fromUtf8(out).trimmed();

    static const QRegularExpression s_bracketRe(QStringLiteral("\\[([^\\]]+)\\]"));
    static const QRegularExpression s_idRe(QStringLiteral("^[0-9a-fA-F]{4}(:[0-9a-fA-F]{4})?$"));
    QString name;
    for (auto it = s_bracketRe.globalMatch(line); it.hasNext();) {
        const auto match = it.next();
        if (!s_idRe.match(match.captured(1)).hasMatch()) {
            name = match.captured(1);
        }
    }
    if (!name.isEmpty()) {
        return cleanName(name);
    }

    static const QRegularExpression s_colonRe(QStringLiteral(":\\s+(.+)"));
    const auto colon = s_colonRe.match(line);
    if (colon.hasMatch()) {
        static const QRegularExpression s_tailRe(
            QStringLiteral("\\s*\\[[0-9a-fA-F]{4}(:[0-9a-fA-F]{4})?\\](\\s*\\(rev[^)]*\\))?\\s*$"));
        return cleanName(colon.captured(1).replace(s_tailRe, QString()));
    }

    return {};
}

QList<DisplayController> parseDisplayControllers(const QByteArray& out) {
    static const QRegularExpression s_slotRe(
        QStringLiteral("^([0-9a-fA-F]{4}:[0-9a-fA-F]{2}:[0-9a-fA-F]{2}\\.[0-9a-fA-F])\\s"));
    static const QRegularExpression s_classRe(
        QStringLiteral("vga|3d controller|display"), QRegularExpression::CaseInsensitiveOption);

    QList<DisplayController> controllers;
    const QStringList lines = QString::fromUtf8(out).split(u'\n');
    for (const QString& line : lines) {
        const auto slot = s_slotRe.match(line);
        if (!slot.hasMatch() || !s_classRe.match(line).hasMatch()) {
            continue;
        }
        DisplayController controller;
        controller.slot = slot.captured(1);
        controller.nvidia =
            line.contains(QStringLiteral("[10de:")) || line.contains(QStringLiteral("nvidia"), Qt::CaseInsensitive);
        controller.name = parseLspciName(line.toUtf8());
        controllers.append(controller);
    }
    return controllers;
}

void NvidiaDmonParser::parseHeader(const QString& text) {
    static const QRegularExpression s_spaces(QStringLiteral("\\s+"));
    QStringList parts = text.split(s_spaces, Qt::SkipEmptyParts);
    if (parts.value(0) == QStringLiteral("#")) {
        parts.removeFirst();
    }
    const int sm = static_cast<int>(parts.indexOf(QStringLiteral("sm")));
    if (sm < 0) {
        return;
    }
    m_gpuIndex = static_cast<int>(parts.indexOf(QStringLiteral("gpu")));
    m_smIndex = sm;
    m_encIndex = static_cast<int>(parts.indexOf(QStringLiteral("enc")));
    m_decIndex = static_cast<int>(parts.indexOf(QStringLiteral("dec")));
    m_gtempIndex = static_cast<int>(parts.indexOf(QStringLiteral("gtemp")));
}

std::optional<NvidiaSample> NvidiaDmonParser::feed(const QByteArray& line) {
    const QString text = QString::fromUtf8(line).trimmed();
    if (text.isEmpty()) {
        return std::nullopt;
    }
    if (text.startsWith(u'#')) {
        if (m_smIndex < 0) {
            parseHeader(text);
        }
        return std::nullopt;
    }
    if (m_smIndex < 0) {
        return std::nullopt;
    }

    static const QRegularExpression s_spaces(QStringLiteral("\\s+"));
    const QStringList parts = text.split(s_spaces, Qt::SkipEmptyParts);
    const auto parseInt = [&parts](int index, int& out) {
        if (index < 0 || index >= parts.size()) {
            return false;
        }
        bool ok = false;
        const int value = parts.at(index).toInt(&ok);
        if (!ok) {
            return false;
        }
        out = value;
        return true;
    };

    int gpu = 0;
    if (m_gpuIndex >= 0 && (!parseInt(m_gpuIndex, gpu) || gpu != 0)) {
        return std::nullopt;
    }

    int sm = 0;
    if (!parseInt(m_smIndex, sm)) {
        return std::nullopt;
    }
    int enc = 0;
    int dec = 0;
    if (m_encIndex >= 0 && !parseInt(m_encIndex, enc)) {
        return std::nullopt;
    }
    if (m_decIndex >= 0 && !parseInt(m_decIndex, dec)) {
        return std::nullopt;
    }

    NvidiaSample sample;
    sample.usage = std::clamp(static_cast<qreal>(sm + enc + dec) / 100.0, 0.0, 1.0);
    if (m_gtempIndex >= 0 && m_gtempIndex < parts.size()) {
        bool tempOk = false;
        const qreal temp = parts.at(m_gtempIndex).toDouble(&tempOk);
        if (tempOk) {
            sample.temperature = temp;
        }
    }
    return sample;
}

bool NvidiaDmonParser::ready() const {
    return m_smIndex >= 0;
}

PciPower pciPowerState(const QString& pciPath) {
    if (pciPath.isEmpty()) {
        return PciPower::Unknown;
    }

    QFile runtime(pciPath + QStringLiteral("/power/runtime_status"));
    if (runtime.open(QIODevice::ReadOnly | QIODevice::Text)) {
        const QString s = QString::fromUtf8(runtime.readAll()).trimmed().toLower();
        runtime.close();
        if (s == QStringLiteral("suspended")) {
            return PciPower::Suspended;
        }
        if (s == QStringLiteral("active")) {
            return PciPower::Active;
        }
        return PciPower::Unknown;
    }

    QFile power(pciPath + QStringLiteral("/power_state"));
    if (power.open(QIODevice::ReadOnly | QIODevice::Text)) {
        const QString s = QString::fromUtf8(power.readAll()).trimmed().toLower();
        power.close();
        if (s == QStringLiteral("d0")) {
            return PciPower::Active;
        }
        if (s.startsWith(QStringLiteral("d"))) {
            return PciPower::Suspended;
        }
    }

    return PciPower::Unknown;
}

QString pciDevicePath(const QString& slot) {
    if (slot.isEmpty()) {
        return {};
    }
    QString direct = QStringLiteral("/sys/bus/pci/devices/") + slot;
    if (QFile::exists(direct)) {
        return direct;
    }
    QDirIterator it(QStringLiteral("/sys/bus/pci/devices"), QDir::Dirs | QDir::NoDotAndDotDot);
    while (it.hasNext()) {
        const QString path = it.next();
        if (it.fileName().endsWith(u':' + slot)) {
            return path;
        }
    }
    return {};
}

QStringList drmCards() {
    static const QRegularExpression s_cardRe(QStringLiteral("^card\\d+$"));
    const QStringList entries =
        QDir(QStringLiteral("/sys/class/drm"))
            .entryList(QStringList() << QStringLiteral("card*"), QDir::Dirs | QDir::NoDotAndDotDot);
    QStringList cards;
    for (const QString& entry : entries) {
        if (s_cardRe.match(entry).hasMatch()) {
            cards << entry;
        }
    }
    return cards;
}

QString cardForPciSlot(const QString& slot) {
    static const QRegularExpression s_cardRe(QStringLiteral("^card\\d+$"));

    const QString pciPath = pciDevicePath(slot);
    if (pciPath.isEmpty()) {
        return {};
    }
    const QStringList cards = QDir(pciPath + QStringLiteral("/drm")).entryList(QDir::Dirs | QDir::NoDotAndDotDot);
    for (const QString& card : cards) {
        if (s_cardRe.match(card).hasMatch()) {
            return card;
        }
    }
    return {};
}

std::optional<qreal> cardUsagePercent(const QString& card) {
    if (const auto busy = readNumberFile(QStringLiteral("/sys/class/drm/%1/device/gpu_busy_percent").arg(card))) {
        return busy;
    }
    return maxEngineBusyPercent(card);
}

bool hasBusyCounter() {
    static const QRegularExpression s_cardRe(QStringLiteral("^card\\d+$"));

    QDirIterator it(QStringLiteral("/sys/class/drm"), QDir::Dirs | QDir::NoDotAndDotDot);
    while (it.hasNext()) {
        const QString path = it.next();
        if (s_cardRe.match(it.fileName()).hasMatch() &&
            QFile::exists(path + QStringLiteral("/device/gpu_busy_percent"))) {
            return true;
        }
    }
    return false;
}

bool hasIntelGpu() {
    static const QRegularExpression s_cardRe(QStringLiteral("^card\\d+$"));

    QDirIterator it(QStringLiteral("/sys/class/drm"), QDir::Dirs | QDir::NoDotAndDotDot);
    while (it.hasNext()) {
        const QString path = it.next();
        if (!s_cardRe.match(it.fileName()).hasMatch()) {
            continue;
        }
        if (QFile::exists(path + QStringLiteral("/gt/gt0/rps_cur_freq_mhz"))) {
            return true;
        }
    }
    return !xeFrequencyDirs().isEmpty();
}

bool slotHasXePmu(const QString& slot) {
    if (slot.isEmpty()) {
        return !QDir(QStringLiteral("/sys/bus/event_source/devices"))
                    .entryList(QStringList() << QStringLiteral("xe_*"), QDir::Dirs | QDir::NoDotAndDotDot)
                    .isEmpty();
    }
    QString device = slot;
    device.replace(u':', u'_');
    return QFile::exists(QStringLiteral("/sys/bus/event_source/devices/xe_") + device + QStringLiteral("/type"));
}

QString xeHelperExecutable() {
    const auto usable = [](const QString& path) {
        return !path.isEmpty() && !QFileInfo(path).isDir() && QFileInfo(path).isExecutable();
    };

    QString privileged = QStringLiteral("/usr/lib/caelestia/scripts/caelestia-xe-helper");
    if (usable(privileged)) {
        return privileged;
    }
    QString fromPath = QStandardPaths::findExecutable(QStringLiteral("caelestia-xe-helper"));
    if (usable(fromPath)) {
        return fromPath;
    }
    const QString binDir = qEnvironmentVariable("CAELESTIA_BIN_DIR");
    if (!binDir.isEmpty()) {
        const QString candidate = binDir + QStringLiteral("/caelestia-xe-helper");
        if (usable(candidate)) {
            return candidate;
        }
    }
    const QString local = QDir::homePath() + QStringLiteral("/.local/bin/caelestia-xe-helper");
    return usable(local) ? local : QString();
}

GenericTarget resolveGenericTarget(const QString& slot) {
    GenericTarget target;
    target.slot = slot;
    target.xePmu = slotHasXePmu(slot);
    if (!slot.isEmpty()) {
        target.card = cardForPciSlot(slot);
    } else if (!target.xePmu) {
        for (const QString& card : drmCards()) {
            if (cardUsagePercent(card)) {
                target.card = card;
                break;
            }
        }
    }
    return target;
}

} // namespace caelestia::services::gpu
