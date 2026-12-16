// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <qguiapplication.h>
#include <qpa/qplatformnativeinterface.h>
#include <qwindow.h>

#include <wayland-client.h>

namespace caelestia::services {

inline wl_surface* surfaceFor(QWindow* window) {
    if (!window || !window->handle()) {
        return nullptr;
    }

    auto* native = QGuiApplication::platformNativeInterface();
    if (!native) {
        return nullptr;
    }
    return static_cast<wl_surface*>(native->nativeResourceForWindow(QByteArrayLiteral("surface"), window));
}

} // namespace caelestia::services
