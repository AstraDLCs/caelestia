#pragma once

#include <qelapsedtimer.h>
#include <qhash.h>
#include <qobject.h>
#include <qqmlintegration.h>
#include <qvariantlist.h>

namespace caelestia::services {

class ProcessReader : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(QVariantList all READ all NOTIFY allChanged)
    Q_PROPERTY(int cores READ cores CONSTANT)

public:
    explicit ProcessReader(QObject* parent = nullptr);

    [[nodiscard]] QVariantList all() const;
    [[nodiscard]] int cores() const;

    Q_INVOKABLE void sample();

signals:
    void allChanged();

private:
    QHash<int, quint64> m_prevTicks;
    QElapsedTimer m_timer;
    QVariantList m_all;
    int m_cores = 1;
};

} // namespace caelestia::services