# Multi-monitor handling: industry research and gap analysis

This note collects what desktop platform owners and the Wayland/Qt specs say about multi-monitor
behaviour, and what that implies for the shell. Every claim links to the primary source that
owns it.

## What the platform owners require

### Wayland / KWin

- An output is a rectangle in the **global compositor coordinate space**. `wl_output.geometry`
  gives its `x`, `y`, physical size, make/model and transform, but the size of a mode is in
  hardware units and is *not* the size in compositor space when the output is scaled. Clients
  that need the compositor-space rect must use `xdg_output.logical_size`.
  <https://wayland.app/protocols/xdg-output-unstable-v1>, <https://python-wayland.org/wayland/wl_output/>
- Under fractional scaling the compositor sets a **per-surface** preferred scale. The scale is
  the numerator of a fraction over 120, sent with `wp_fractional_scale_v1.preferred_scale`, and
  changes with the output a surface is on. `wl_surface` buffer scale stays 1 and the surface
  uses `wp_viewport` to present a scaled buffer at its logical size.
  <https://wayland.app/protocols/fractional-scale-v1>
- KDE's own output configuration protocol describes the display device independently of
  `wl_output`: it carries geometry, mode list, per-output scale, transform, enabled state,
  serial/EDID and mode IDs. It is published for **every** device, including ones the
  compositor is not currently presenting as a `wl_output`, and re-announces on hotplug.
  <https://github.com/KDE/plasma-wayland-protocols/blob/master/src/protocols/outputdevice.xml>
- `kscreen-doctor` applies the **whole output configuration atomically**: exit codes
  distinguish a bad output id (8), a bad mode id (9), a bad position (5), and so on.
  <https://lxr.kde.org/source/plasma/libkscreen/src/doctor/main.cpp>
- libkscreen's `Config` knows about a **primary display**, per-output scaling, and non-writable
  backends; `Output.priority` is documented as an active-configuration property that is not
  affected by a mode or orientation change until the config is applied.
  <https://lxr.kde.org/source/plasma/libkscreen/src/config.h?v=stable-kf5-qt5>,
  <https://github.com/KDE/libkscreen/blob/master/src/output.h>
- KWin's scripting API emits `screensChanged` when the output list changes, `screenAdded` /
  `screenRemoved`, and `outputChanged` when a window's screen changes (including because a
  screen was added/removed or its geometry changed). Desktops can also be per-output
  (`setCurrentDesktopForScreen`, `desktopChanged(..., output)`).
  <https://develop.kde.org/docs/plasma/kwin/api/>

### Qt / QML

- `QScreen.geometry` is in logical pixels; `devicePixelRatio` converts logical to device pixels.
  Qt Quick scales item sizes by DPR automatically, so sizes should be written in
  device-independent pixels and DPR consulted only for low-level pixel work.
  <https://doc.qt.io/qt-6/qscreen.html>
- Quickshell's `Variants` creates and destroys a delegate instance per value in `model` and
  updates instances when the model changes; its documented use is one copy of a window per
  `Quickshell.screens` entry.
  <https://quickshell.org/docs/v0.3.0/types/Quickshell/Variants/>

### GNOME / Mutter

- Monitor layout is stored per hardware set: one `<configuration>` in `monitors.xml` for each
  set of connected monitors, so an arrangement configured on a desk is remembered and restored
  when the same set returns. Configurations for other hardware states are deliberately left
  intact. The user file takes priority and Settings talks to Mutter over D-Bus.
  <https://raw.githubusercontent.com/GNOME/mutter/main/doc/monitor-configuration.md>

### Windows

- Processes declare a DPI awareness mode; **Per Monitor V2** is the current mode for apps that
  should adapt to displays with different scaling. Per-monitor behaviour is a process-wide
  declaration, not a per-window one.
  <https://learn.microsoft.com/en-us/windows/win32/hidpi/setting-the-default-dpi-awareness-for-a-process>
- Display topology is a list of source/target **paths** returned in path priority order, with
  active and inactive paths distinguishable, plus per-target identity and preferred mode.
  <https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-querydisplayconfig>

### Android

- Treat the display that a window is actually on as part of the window's context: `Display`
  metrics (size, density, refresh rate, HDR) can differ per display and change when the window
  moves. Hard-coding values from the phone's screen breaks on an external display.
  <https://developer.android.com/develop/adaptive-apps/guides/support-connected-displays>
- When a display disconnects, the activity on it is moved to the primary display and the size
  and density change must be handled without losing UI state.
  <https://developer.android.com/develop/adaptive-apps/guides/support-connected-displays>

## The consistent principles

1. **Identity is the output device, not the connector order.** Physical arrangements are keyed
   by the set of hardware (Mutter's per-hardware configurations, Windows' path set), not by the
   order the compositor happened to announce them.
2. **Geometry and scale are per-output, live, and different kinds of number.** A mode is in
   hardware pixels; the compositor-space rect is in logical pixels; the scale is a ratio the
   compositor can change per surface.
3. **Hotplug is a normal state transition, not an error.** Add/remove/geometry-change events are
   the contract; unplugging must move or drop state deliberately.
4. **The target display is derived from the interaction.** Cursor position, focused window, or
   the window's own screen decides where a new surface lands; the primary display is only a
   fallback.
5. **Configuration changes are atomic and confirmable.** A layout change can leave the user
   looking at a dead screen, so it is applied as one transaction and reverted if not confirmed.

## Current gaps in this repository

### Gaps against principle 1 — identity

- `Kwin.monitors` is a mock built from `Quickshell.screens` in announcement order, with the
  first-reported screen flagged as focused (`shell/services/Kwin.qml`). This is not KWin's
  monitor model: real `wl_output`/`outputdevice` order is connector order, which changes across
  sleep and hotplug (see `shell/services/screenorder.js` and its callers in
  `shell/services/Screens.qml`). Anything that reads a fake monitor's `focused`,
  `activeWorkspace` or `specialWorkspace` is reading placeholders.
- The mock's `activeWorkspace`/`specialWorkspace` are always an empty default, so a per-monitor
  workspace widget (`shell/modules/bar/components/workspaces/SpecialWorkspaces.qml`) reads
  nothing under `Config.bar.workspaces.perMonitor`, while the shared path reads
  `Kwin.focusedMonitor`.
- There is no persistence of per-arrangement shell state, and no layer that keys anything by
  the set of connected outputs.

### Gaps against principle 2 — geometry and scale

- The shell's own surfaces are positioned by Qt/Quickshell in logical pixels, which is correct,
  but `Screens.screens` reorders only via the KDE primary and only from KScreen's `outputs`.
  There is no single source that combines the compositor-space rect, the KDE priority and the
  stable device identity.
- Hotplug settle uses a fixed 1 s timer (`Displays.qml` `settleTimer`) before re-reading
  KScreen; an output that re-announces later is still handled by the next resize, but display
  priority/geometry churn in that window is not debounced by anything else.

### Gaps against principle 3 — hotplug transitions

- `Kwin.qml` caches fake monitor objects by `screen.name` and deletes entries for names that
  disappear. Any state stored on the monitor object is silently lost on unplug, and re-plugging
  creates a fresh object with `focused` reset to `index === 0`.
- `KWinActiveWindowBridge::activeOutputName` is only updated when an active window exists;
  with no focused window (or after all windows close) it keeps the last value, so
  `Kwin.focusedMonitor` can point at a screen that no longer exists until another window
  focuses. `Kwin.cursorOutputName()` queries KWin synchronously over D-Bus and is the fallback
  used by notifications and drawer targeting, which is a blocking call on the shell's thread.
- `Displays` emits `layoutApplied` right after the write process exits, before KScreen is known
  to have re-announced the new geometry; brightness re-assert and the UI then read `outputs`
  from the previous read.

### Gaps against principle 4 — target display

- The settings UI has no way to set the primary display, arrange/position outputs, or mirror
  them (`DisplayPage.qml` exposes only enable, mode, scale, rotation, HDR). Those remain
  KDE-only, so the shell cannot restore an arrangement it owns; only KScreen's saved layout
  applies.
- Notifications take `CursorOutputName` and fall back to `focusedMonitor`; because the latter
  is the mock, the fallback lands on the first-announced screen rather than the focused one.

### Gaps against principle 5 — atomic, confirmable changes

- The revert flow exists (`Displays.revertLayout` and the keep/revert dialog), which matches
  the platform contract, but the "previous layout" is built from the last confirmed
  `Displays.outputs` read. If the read raced the previous apply (see above), a revert can
  restore geometry that was itself provisional.

## Actionable insights

In rough priority order, each mapped to the gap it closes:

1. **Give `Kwin.monitors` a real backing.** Use `outputdevice`/KScreen for identity, mode,
   scale, geometry and enabled state rather than fabricating monitors from announcement order;
   keep the mock only as an explicit fallback. Closes the focused/workspace gaps and removes
   the "first screen is focused" lie.
2. **Make the focused output authoritative and event-driven.** Derive it from KWin's
   `outputChanged`/`screensChanged` events (or the active window's output) instead of a
   blocking `activeOutputName` D-Bus call per query, and invalidate it when the output it names
   disappears. This fixes targeting after hotplug and removes a sync D-Bus call from hot paths.
3. **Key per-output shell state by hardware set, not connector name.** Follow Mutter: store the
   arrangement (order, enabled, per-screen config) for the set of devices, so returning to the
   dock reproduces the layout and unplug leaves other arrangements intact.
4. **Expose the missing layout controls in Nexus** — primary selection, relative positioning
   and mirroring — by sending the full atomic `kscreen-doctor` command for the whole layout,
   then confirming via the existing keep/revert contract. Add position and primary to the
   layout signature so a revert can't restore a half-applied arrangement.
5. **Treat the settle window as data, not a timer.** After an apply, wait for the output set
   and geometry to match the requested layout before emitting `layoutApplied`, so downstream
   consumers (brightness, widgets, seat targeting) act on the layout that actually landed.
6. **Add a focused test that simulates hotplug** — remove the focused output, verify focus
   falls to a real output, the fake monitor cache does not resurrect a stale focus, and
   cursor-derived targeting never returns a missing output.

## What upstream (`caelestia-dots/shell`) does

Upstream is Hyprland-based, so its monitor objects are real (`HyprlandMonitor`), not a mock.
The transferable ideas:

- **Real monitor model per screen.** `Hypr.monitorFor(screen)` returns the compositor's own
  monitor object; `Workspaces.qml` and `SpecialWorkspaces.qml` are parameterised on
  `HyprlandMonitor` and read `monitor.activeWorkspace`, `monitor.specialWorkspace` and
  `monitor→workspaces` membership. Nothing fabricates focus or workspace fields.
- **Event-driven refresh.** `Hypr.qml` listens to Hyprland's raw events and calls
  `refreshMonitors()` on `focusedmon`/`activespecial` and on any `*mon*` event; windows/workspaces
  refresh on their own events. State is re-read on change rather than polled or held stale.
- **Per-monitor "which monitor is this workspace on" awareness for shared workspace views.**
  `Workspace.qml` computes `onOtherMonitor` by comparing the workspace's owning monitor to the
  bar's monitor and dims it, so a non-per-monitor workspace strip still shows the correct
  location. Upstream also has a `perMonitor` option and a bool-normalisation fix (#2050) for
  `onOtherMonitor`.
- **Per-monitor config keyed by monitor name with global fallback.**
  `~/.config/caelestia/monitors/<monitor_name>/shell.json` overrides the global config, and
  per-monitor configs inherit unset keys from global (`ConfigSingleton`/`LayerRegistry`).
  Our port already carries `GlobalConfig.forScreen`; the upstream layout is the reference.
- **In-progress work to watch: per-monitor popup notifications**
  (`upstream/refactor/per-monitor-popup-notifs`, not yet on `main`). It adds a `NotifPopups`
  model that routes popup groups per monitor using `screenState` and the screen's `fullscreen`
  flag, instead of a global `shouldShowPopup()`. This matches our gap where notifications target
  `cursorOutputName() || focusedMonitor` (a fallback to the first-announced mock screen).
- **Upstream does not solve the configuration side.** There is no layout/primary/mirror
  management or `kscreen-doctor` equivalent; that stays KDE-specific work from the platform
  research above.
- **Upstream still keys per-monitor config by connector name**, which has the same
  identity problem our code has; the platform research (Mutter per-hardware sets) is a step
  further than upstream here.

## Sources

- Quickshell `Variants`: <https://quickshell.org/docs/v0.3.0/types/Quickshell/Variants/>
- Wayland fractional scale protocol: <https://wayland.app/protocols/fractional-scale-v1>
- Wayland `wl_output` / `xdg-output`: <https://python-wayland.org/wayland/wl_output/>,
  <https://wayland.app/protocols/xdg-output-unstable-v1>
- KDE output-device protocol:
  <https://github.com/KDE/plasma-wayland-protocols/blob/master/src/protocols/outputdevice.xml>
- KDE libkscreen `Config` / `Output`:
  <https://lxr.kde.org/source/plasma/libkscreen/src/config.h?v=stable-kf5-qt5>,
  <https://github.com/KDE/libkscreen/blob/master/src/output.h>
- `kscreen-doctor` CLI: <https://lxr.kde.org/source/plasma/libkscreen/src/doctor/main.cpp>
- KWin scripting API: <https://develop.kde.org/docs/plasma/kwin/api/>
- Qt `QScreen`: <https://doc.qt.io/qt-6/qscreen.html>
- Mutter monitor configuration:
  <https://raw.githubusercontent.com/GNOME/mutter/main/doc/monitor-configuration.md>
- Windows DPI awareness:
  <https://learn.microsoft.com/en-us/windows/win32/hidpi/setting-the-default-dpi-awareness-for-a-process>
- Windows `QueryDisplayConfig`:
  <https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-querydisplayconfig>
- Android connected displays:
  <https://developer.android.com/develop/adaptive-apps/guides/support-connected-displays>
- Upstream `Hypr.qml`, `Screens.qml`, `ShellState.qml`, `Workspace.qml`, `Notifs.qml`:
  <https://github.com/caelestia-dots/shell/tree/main>
- Upstream commits/PRs: per-monitor workspaces (`609f00be9` / #2039) and
  `onOtherMonitor` bool fix (`103e55382` / #2050); per-monitor popup notifications branch
  `refactor/per-monitor-popup-notifs` (`12b4359e5`).
