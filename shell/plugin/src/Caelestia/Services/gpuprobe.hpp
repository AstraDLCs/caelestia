#pragma once

#include <qbytearray.h>
#include <qlist.h>
#include <qstring.h>
#include <qstringlist.h>

#include <cstdint>
#include <optional>

namespace caelestia::services::gpu {

struct DisplayController {
    QString slot;
    QString name;
    bool nvidia = false;
};

struct NvidiaSample {
    qreal usage = 0.0;
    qreal temperature = -1.0;
};

struct GenericTarget {
    QString slot;
    QString card;
    bool xePmu = false;
};

enum class PciPower : std::uint8_t {
    Active,
    Suspended,
    Unknown,
};

class NvidiaDmonParser {
public:
    std::optional<NvidiaSample> feed(const QByteArray& line);
    [[nodiscard]] bool ready() const;

private:
    void parseHeader(const QString& text);

    int m_gpuIndex = -1;
    int m_smIndex = -1;
    int m_encIndex = -1;
    int m_decIndex = -1;
    int m_gtempIndex = -1;
};

QString cleanName(QString s);
QString parseNvidiaName(const QByteArray& out);
QString parseGlxinfoName(const QByteArray& out);
QString parseLspciName(const QByteArray& out);
QList<DisplayController> parseDisplayControllers(const QByteArray& out);

PciPower pciPowerState(const QString& pciPath);
QString pciDevicePath(const QString& slot);
QString cardForPciSlot(const QString& slot);
QStringList drmCards();
std::optional<qreal> cardUsagePercent(const QString& card);
bool hasBusyCounter();
bool hasIntelGpu();
bool slotHasXePmu(const QString& slot);
QString xeHelperExecutable();
GenericTarget resolveGenericTarget(const QString& slot);

} // namespace caelestia::services::gpu
