.pragma library

// When Caelestia hands the desktop to the external engine (skwd + the Plasma wallpaper
// plugin), each wallpaper is streamed from a renderer process plasmashell owns. Nothing
// restarts one that exits and nothing reports it: the plugin keeps painting the last
// frame, and after a plasmashell restart there is no frame at all, so the desktop is
// black while the shell's own bar, dock and widgets stay up (issue #1535).

// One empty poll can be a renderer still starting after an apply; two in a row cannot.
var MISSES_BEFORE_REPAIR = 2;

// A repair that did not stick must not become a re-apply loop: each failed attempt
// doubles the wait, up to ten minutes.
var BASE_COOLDOWN_MS = 60000;
var MAX_COOLDOWN_MS = 600000;

function cooldownFor(attempts) {
    if (attempts <= 0)
        return 0;

    const cooldown = BASE_COOLDOWN_MS * Math.pow(2, attempts - 1);
    return Math.min(cooldown, MAX_COOLDOWN_MS);
}

// state: {
//   external: the external engine owns the desktop and a wallpaper is selected,
//   rendererSeen: the last poll found a renderer process,
//   misses: empty polls since the last renderer,
//   repairing: a repair is in flight,
//   attempts: repairs since the renderer was last seen,
//   lastRepairAt / now: milliseconds, Date.now()
// }
//
//   "idle"   nothing to watch,
//   "reset"  the renderer is there, forget the outage,
//   "count"  first empty poll, wait for another,
//   "wait"   an outage in progress but too early to repair,
//   "repair" apply the wallpaper again.
function decide(state) {
    if (!state.external)
        return "idle";

    if (state.rendererSeen)
        return "reset";

    if (state.repairing)
        return "wait";

    if (state.misses < MISSES_BEFORE_REPAIR)
        return "count";

    if (state.now - state.lastRepairAt < cooldownFor(state.attempts))
        return "wait";

    return "repair";
}
