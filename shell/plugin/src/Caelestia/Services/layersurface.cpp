// SPDX-License-Identifier: GPL-3.0-only
#include "layersurface.hpp"

#include <qquickitem.h>
#include <qquickwindow.h>
#include <qrunnable.h>

#include <wayland-client.h>

#include "waylandsurface.hpp"

namespace caelestia::services {

LayerSurface::LayerSurface(QObject* parent)
    : QObject(parent) {}

void LayerSurface::commit(QQuickItem* content) {
    auto* window = content ? content->window() : nullptr;
    if (!window || !window->isVisible())
        return;

    // Quickshell sends layer-shell requests during polish. A covered window can
    // wait indefinitely for the frame that would commit them.
    content->ensurePolished();
    auto* surface = surfaceFor(window);
    if (!surface)
        return;

    // Serialize the state-only commit with buffer swaps. Once Qt stops
    // exposing the window the render loop is idle and drops NoStage jobs.
    if (window->isExposed()) {
        window->scheduleRenderJob(QRunnable::create([surface] {
            wl_surface_commit(surface);
        }),
            QQuickWindow::NoStage);
    } else {
        wl_surface_commit(surface);
    }
}

} // namespace caelestia::services
