// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <qquickitem.h>

#include <QObject>
#include <QQmlEngine>

namespace caelestia::services {

class LayerSurface : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    explicit LayerSurface(QObject* parent = nullptr);

    Q_INVOKABLE static void commit(QQuickItem* content);
};

} // namespace caelestia::services
