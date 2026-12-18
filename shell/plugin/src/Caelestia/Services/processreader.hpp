#pragma once

#include <qabstractitemmodel.h>
#include <qelapsedtimer.h>
#include <qhash.h>
#include <qobject.h>
#include <qqmlintegration.h>
#include <qstring.h>
#include <qtypes.h>
#include <qvector.h>

#include "tickingservice.hpp"

namespace caelestia::services {

class ProcessModel : public QAbstractListModel {
    Q_OBJECT

public:
    enum Roles : quint16 {
        PidRole = Qt::UserRole + 1,
        NameRole,
        CpuRole,
        MemoryRole,
        OwnRole,
    };

    struct Entry {
        int pid = 0;
        QString name;
        qreal cpu = 0.0;
        qreal memory = 0.0;
        bool own = false;
    };

    explicit ProcessModel(QObject* parent = nullptr);

    [[nodiscard]] int rowCount(const QModelIndex& parent = {}) const override;
    [[nodiscard]] QVariant data(const QModelIndex& index, int role = Qt::DisplayRole) const override;
    [[nodiscard]] QHash<int, QByteArray> roleNames() const override;

    void setEntries(QVector<Entry> entries);

private:
    QVector<Entry> m_entries;
};

class ProcessReader : public TickingService {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(QAbstractListModel* model READ model CONSTANT)
    Q_PROPERTY(int cores READ cores CONSTANT)
    Q_PROPERTY(QString sortBy READ sortBy WRITE setSortBy NOTIFY sortByChanged)
    Q_PROPERTY(int count READ count WRITE setCount NOTIFY countChanged)
    Q_PROPERTY(bool empty READ empty NOTIFY processesChanged)
    Q_PROPERTY(qreal maxCpu READ maxCpu NOTIFY processesChanged)
    Q_PROPERTY(qreal maxMemory READ maxMemory NOTIFY processesChanged)

public:
    explicit ProcessReader(QObject* parent = nullptr);

    [[nodiscard]] QAbstractListModel* model() const;
    [[nodiscard]] int cores() const;
    [[nodiscard]] QString sortBy() const;
    void setSortBy(const QString& sortBy);
    [[nodiscard]] int count() const;
    void setCount(int count);
    [[nodiscard]] bool empty() const;
    [[nodiscard]] qreal maxCpu() const;
    [[nodiscard]] qreal maxMemory() const;

    Q_INVOKABLE bool kill(int pid);

signals:
    void sortByChanged();
    void countChanged();
    void processesChanged();

protected:
    void tick() override;

private:
    struct ProcessTicks {
        quint64 total = 0;
        quint64 startTime = 0;
    };

    struct Sample {
        QVector<ProcessModel::Entry> entries;
        QHash<int, ProcessTicks> ticks;
    };

    [[nodiscard]] Sample collectSample(qreal elapsedSec) const;
    void resetBaseline();
    void rebuildModel();

    ProcessModel* m_model;
    QHash<int, ProcessTicks> m_previousTicks;
    QElapsedTimer m_sampleTimer;
    QVector<ProcessModel::Entry> m_entries;
    QString m_sortBy = QStringLiteral("cpu");
    int m_count = 5;
    int m_cores = 1;
    qreal m_maxCpu = 0.0;
    qreal m_maxMemory = 0.0;
    bool m_hasBaseline = false;
};

} // namespace caelestia::services
