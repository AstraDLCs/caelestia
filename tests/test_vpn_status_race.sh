#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VPN="$REPO_ROOT/shell/services/VPN.qml"

have_node() {
    command -v node >/dev/null 2>&1
}

# Extracts the real functions, change handlers and process wiring from VPN.qml
# and drives them with a virtual clock and fake processes, so the races below
# exercise the production code paths rather than a reimplementation.
run_vpn_harness() {
    local scenario="$1"
    local harness
    harness="$(mktemp "${TMPDIR:-/tmp}/caelestia-vpn-race.XXXXXX.mjs")"
    cat > "$harness" <<'EOF'
import { readFileSync } from "node:fs";

const src = readFileSync(process.argv[2], "utf8");

function qmlFn(name) {
    const marker = "    function " + name + "(";
    const start = src.indexOf(marker);
    if (start === -1) throw new Error("missing function " + name);
    const open = src.indexOf("{", start);
    let depth = 0;
    for (let i = open; i < src.length; i++) {
        if (src[i] === "{") depth++;
        else if (src[i] === "}" && --depth === 0) {
            const head = src.slice(start + "    function ".length, open);
            const paren = head.indexOf("(");
            const args = head.slice(paren + 1, head.lastIndexOf(")")).replace(/: [A-Za-z<>?]+/g, "");
            return { args, body: src.slice(open + 1, i) };
        }
    }
    throw new Error("unbalanced braces in " + name);
}

function qmlHandler(name) {
    const marker = "    " + name + ": {";
    const start = src.indexOf(marker);
    if (start === -1) throw new Error("missing handler " + name);
    const open = src.indexOf("{", start);
    let depth = 0;
    for (let i = open; i < src.length; i++) {
        if (src[i] === "{") depth++;
        else if (src[i] === "}" && --depth === 0) return src.slice(open + 1, i);
    }
    throw new Error("unbalanced braces in handler " + name);
}

// Virtual clock: advanceTo() runs every scheduled callback due at or before t,
// in chronological (then insertion) order.
function makeClock() {
    let now = 0, seq = 0;
    const queue = [];
    const schedule = (fn, delay = 0) => {
        const h = { at: now + delay, seq: seq++, fn, cancelled: false };
        queue.push(h);
        return h;
    };
    return {
        schedule,
        cancel: h => { if (h) h.cancelled = true; },
        callLater: fn => { queue.push({ at: now, seq: seq++, fn, cancelled: false }); },
        advanceTo(t) {
            for (;;) {
                const due = queue
                    .filter(h => !h.cancelled && h.at <= t)
                    .sort((a, b) => a.at - b.at || a.seq - b.seq);
                if (!due.length) break;
                const h = due[0];
                h.cancelled = true;
                now = h.at;
                h.fn();
            }
            now = t;
        },
        get now() { return now; }
    };
}

// Fake Quickshell Process: running starts a command; a result is delivered
// after `duration` ms (the duration is what lets a query capture a state
// before the command the user ran has finished).
function makeProcess(clock, run, duration) {
    const handlers = {};
    const proc = {
        _running: false,
        command: [],
        get running() { return this._running; },
        set running(v) {
            if (v === this._running) return; // Quickshell: setting true on a running Process does not restart it
            this._running = v;
            fire("runningChanged", v);
            if (v) {
                const res = run(this.command); // captured at start, delivered at end
                clock.schedule(() => {
                    this._running = false;
                    fire("runningChanged", false);
                    fire("exited", res.exit ?? 0);
                    fire("stdout", res.stdout ?? "");
                    fire("stderr", res.stderr ?? "");
                }, duration);
            }
        },
        exec(cmd) { this.command = cmd; this.running = true; },
        on(ev, fn) { (handlers[ev] ||= []).push(fn); },
    };
    function fire(ev, ...args) { (handlers[ev] || []).forEach(f => f(...args)); }
    return proc;
}

function makeTimer(clock) {
    const handlers = {};
    const timer = {
        interval: 500,
        _running: false,
        _handle: null,
        get running() { return this._running; },
        set running(v) { if (v === this._running) return; this._running = v; if (v) this.start(); else this.stop(); },
        start() {
            if (this._handle) clock.cancel(this._handle);
            this._running = true;
            this._handle = clock.schedule(() => { this._handle = null; (handlers.triggered || []).forEach(f => f()); }, this.interval);
        },
        restart() { this.stop(); this.start(); },
        stop() { if (this._handle) { clock.cancel(this._handle); this._handle = null; } this._running = false; },
        on(ev, fn) { (handlers[ev] ||= []).push(fn); },
    };
    return timer;
}

function buildVpn(env) {
    const clock = env.clock;
    const config = {
        utilities: {
            toasts: { vpnChanged: false },
            vpn: { enabled: env.enabled ?? true, selectedProvider: "ts1", provider: { values: [{ id: "ts1", name: "tailscale" }, { id: "wg1", name: "wireguard" }], at(i) { return this.values[i]; } } }
        }
    };
    const root = {};
    let _connected = false;
    let _status = { connected: false, state: "disconnected", reason: "", authUrl: "", server: "" };
    let _connectPending = false, _disconnectPending = false, _pendingSwitch = "", _autoConnectPending = false, _pendingDisconnect = false;
    let _statusGen = 0, _registerSent = false;

    const tailscaleAdapter = {
        name: "tailscale", display: "Tailscale", iface: "tailscale0", service: "tailscaled",
        connectCmd: ["tailscale", "up"], disconnectCmd: ["tailscale", "down"],
        statusCmd: ["tailscale", "status", "--json"],
        parse: out => root.parseTailscaleStatus(out),
        connectHint: () => "",
    };

    Object.defineProperty(root, "connected", { get: () => _connected, set: v => { if (v === _connected) return; _connected = v; onConnectedChanged(ctx); } });
    Object.defineProperty(root, "status", { get: () => _status, set: v => { _status = v; onStatusChanged(ctx); } });
    Object.defineProperty(root, "connectPending", { get: () => _connectPending, set: v => { _connectPending = v; } });
    Object.defineProperty(root, "disconnectPending", { get: () => _disconnectPending, set: v => { _disconnectPending = v; } });
    Object.defineProperty(root, "pendingSwitchProvider", { get: () => _pendingSwitch, set: v => { _pendingSwitch = v; } });
    Object.defineProperty(root, "autoConnectPending", { get: () => _autoConnectPending, set: v => { _autoConnectPending = v; } });
    Object.defineProperty(root, "pendingDisconnect", { get: () => _pendingDisconnect, set: v => { _pendingDisconnect = v; } });
    Object.defineProperty(root, "statusGen", { get: () => _statusGen, set: v => { _statusGen = v; } });
    Object.defineProperty(root, "registerSent", { get: () => _registerSent, set: v => { _registerSent = v; } });
    let _statusCheckQueued = false; Object.defineProperty(root, "statusCheckQueued", { get: () => _statusCheckQueued, set: v => { _statusCheckQueued = v; } });
    Object.defineProperty(root, "selectedProvider", { get: () => config.utilities.vpn.selectedProvider });
    Object.defineProperty(root, "providers", { get: () => config.utilities.vpn.provider.values });

    Object.defineProperty(root, "connecting", { get: () => connectProc.running || _connectPending });
    Object.defineProperty(root, "disconnecting", { get: () => disconnectProc.running || _disconnectPending });
    root.active = () => {
        if (config.utilities.vpn.selectedProvider === "wg1")
            return { name: "wireguard", displayName: "WireGuard", interface: "wg0",
                connectCmd: ["wg-quick", "up", "wg0"], disconnectCmd: ["wg-quick", "down", "wg0"], statusCmd: ["ip", "link", "show"],
                parse: out => root.parseInterfaceStatus(out, "wg0"), service: "wireguarded", connectHint: () => "" };
        return { name: "tailscale", displayName: "Tailscale", interface: "tailscale0",
            connectCmd: ["tailscale", "up"], disconnectCmd: ["tailscale", "down"], statusCmd: ["tailscale", "status", "--json"],
            parse: out => root.parseTailscaleStatus(out), service: "tailscaled", connectHint: () => "" };
    };

    const ctx = {
        root, config, adapters: [tailscaleAdapter],
        GlobalConfig: config, Toaster: { toast: () => {} }, qsTr: s => s,
        Qt: { callLater: fn => clock.callLater(fn) },
        console,
        connectedChanged: () => {},
        get connected() { return root.connected; }, set connected(v) { root.connected = v; },
        get status() { return root.status; }, set status(v) { root.status = v; },
        get connectPending() { return root.connectPending; }, set connectPending(v) { root.connectPending = v; },
        get disconnectPending() { return root.disconnectPending; }, set disconnectPending(v) { root.disconnectPending = v; },
        get connecting() { return root.connecting; },
        get disconnecting() { return root.disconnecting; },
        get pendingSwitchProvider() { return root.pendingSwitchProvider; }, set pendingSwitchProvider(v) { root.pendingSwitchProvider = v; },
        get autoConnectPending() { return root.autoConnectPending; }, set autoConnectPending(v) { root.autoConnectPending = v; },
        get pendingDisconnect() { return root.pendingDisconnect; }, set pendingDisconnect(v) { root.pendingDisconnect = v; },
        get statusGen() { return root.statusGen; }, set statusGen(v) { root.statusGen = v; },
        get registerSent() { return root.registerSent; }, set registerSent(v) { root.registerSent = v; },
        get active() { return root.active(); },
        get providers() { return root.providers; },
        get selectedProvider() { return config.utilities.vpn.selectedProvider; },
    };
    let _connectedSince = 0, _bytesIn = "", _bytesOut = "", _serverLocation = "", _pingMs = -1;
    Object.defineProperty(ctx, "connectedSince", { get: () => _connectedSince, set: v => { _connectedSince = v; } });
    Object.defineProperty(ctx, "bytesIn", { get: () => _bytesIn, set: v => { _bytesIn = v; } });
    Object.defineProperty(ctx, "bytesOut", { get: () => _bytesOut, set: v => { _bytesOut = v; } });
    Object.defineProperty(ctx, "serverLocation", { get: () => _serverLocation, set: v => { _serverLocation = v; } });
    Object.defineProperty(ctx, "pingMs", { get: () => _pingMs, set: v => { _pingMs = v; } });
    Object.defineProperty(root, "connectedSince", { get: () => _connectedSince, set: v => { _connectedSince = v; } });
    Object.defineProperty(root, "serverLocation", { get: () => _serverLocation, set: v => { _serverLocation = v; } });
    Object.defineProperty(root, "bytesIn", { get: () => _bytesIn, set: v => { _bytesIn = v; } });
    Object.defineProperty(root, "bytesOut", { get: () => _bytesOut, set: v => { _bytesOut = v; } });
    Object.defineProperty(root, "pingMs", { get: () => _pingMs, set: v => { _pingMs = v; } });
    Object.defineProperty(ctx, "statusCheckQueued", { get: () => _statusCheckQueued, set: v => { _statusCheckQueued = v; } });
    const compile = f => new Function("ctx", `with (ctx) { return function(${f.args}) { ${f.body} }; }`)(ctx);

    root.parseTailscaleStatus = compile(qmlFn("parseTailscaleStatus"));
    root.parseInterfaceStatus = compile(qmlFn("parseInterfaceStatus"));
    root.extractAuthUrl = compile(qmlFn("extractAuthUrl"));
    root.createAuthStatus = compile(qmlFn("createAuthStatus"));

    for (const n of ["providerIdAt", "applySelectedProvider", "applyPendingSwitch", "ensureSelection", "reportConnectFailure", "reportDisconnectFailure", "emitStatusToast"]) ctx[n] = root[n] = compile(qmlFn(n));
    for (const n of ["connect", "disconnect", "toggle", "setActiveProvider", "checkStatus", "updateStatus"]) ctx[n] = root[n] = compile(qmlFn(n));

    const statusProc = makeProcess(clock, () => env.runStatus(root.active().statusCmd), env.statusDuration ?? 1500);
    statusProc._gen = 0;
    Object.defineProperty(statusProc, "gen", { get: () => statusProc._gen, set: v => { statusProc._gen = v; } });
    const connectProc = makeProcess(clock, cmd => env.runConnect(cmd), 200);
    const disconnectProc = makeProcess(clock, cmd => env.runDisconnect(cmd), 50);
    const statsProc = makeProcess(clock, () => ({ stdout: "", stderr: "", exit: 0 }), 10);
    const pingProc = makeProcess(clock, () => ({ stdout: "", stderr: "", exit: 0 }), 10);
    const serverProc = makeProcess(clock, () => ({ stdout: "", stderr: "", exit: 0 }), 10);
    const registerProc = makeProcess(clock, () => ({ stdout: "", stderr: "", exit: 0 }), 10);
    const statusCheckTimer = makeTimer(clock);
    statusCheckTimer.interval = 500;
    statusCheckTimer.on("triggered", () => root.checkStatus());
    for (const [k, v] of Object.entries({ statusProc, connectProc, disconnectProc, statsProc, pingProc, serverProc, registerProc, statusCheckTimer })) ctx[k] = v;
    for (const k of ["parseTailscaleStatus", "parseInterfaceStatus", "extractAuthUrl", "createAuthStatus", "providerIdAt", "applySelectedProvider", "applyPendingSwitch", "ensureSelection", "reportConnectFailure", "reportDisconnectFailure", "emitStatusToast", "connect", "disconnect", "toggle", "setActiveProvider", "checkStatus", "updateStatus"]) ctx[k] = root[k];

    // process wiring mirrors VPN.qml
    statusProc.on("runningChanged", running => {
        if (running) {
            statusProc.gen = ++root.statusGen;
            return;
        }
        if (root.statusCheckQueued) {
            root.statusCheckQueued = false;
            root.checkStatus();
        }
    });
    statusProc.on("stdout", text => {
        if (statusProc.gen !== root.statusGen) return; // stale output from a provider that is no longer selected
        root.updateStatus(root.active().parse(text));
    });
    statusProc.on("stderr", text => {
        if (text.trim().length === 0) return;
        const daemonDown = text.includes("doesn't appear to be running") || text.includes("failed to connect") || text.includes("daemon is not running") || (text.includes("not running") && root.active().service);
        if (daemonDown && root.active().service) root.updateStatus({ connected: false, state: "disconnected", reason: "", authUrl: "", server: "" });
    });

    let connectExited = false;
    connectProc.on("runningChanged", running => {
        if (running) { connectExited = false; return; }
        if (!connectExited) root.reportConnectFailure("Could not start");
    });
    connectProc.on("exited", exitCode => {
        connectExited = true;
        clock.callLater(() => {
            if (root.status.state === "needs-auth") return;
            if (exitCode !== 0) { root.reportConnectFailure("Could not connect"); return; }
            statusCheckTimer.start();
        });
    });
    connectProc.on("stdout", data => { const u = root.extractAuthUrl(data); if (u) root.updateStatus(root.createAuthStatus(u)); });
    connectProc.on("stderr", text => {
        const error = text.trim();
        const hint = root.active().connectHint ? root.active().connectHint(error) : "";
        if (hint) { root.updateStatus({ connected: false, state: "disconnected", reason: hint, authUrl: "", server: "" }); return; }
        const u = root.extractAuthUrl(error);
        if (u) root.updateStatus(root.createAuthStatus(u));
        else if (error.includes("already exists")) { root.connectPending = false; root.connected = true; }
    });

    let disconnectExited = false;
    disconnectProc.on("runningChanged", running => {
        if (running) { disconnectExited = false; return; }
        if (!disconnectExited) root.reportDisconnectFailure("Could not start");
    });
    disconnectProc.on("exited", () => { disconnectExited = true; statusCheckTimer.start(); });

    const onConnectedChanged = new Function("ctx", `with (ctx) { ${qmlHandler("onConnectedChanged")} }`);
    const onStatusChanged = new Function("ctx", `with (ctx) { ${qmlHandler("onStatusChanged")} }`);
    const onSelectedProviderChanged = new Function("ctx", `with (ctx) { ${qmlHandler("onSelectedProviderChanged")} }`);
    let _selected = config.utilities.vpn.selectedProvider;
    Object.defineProperty(config.utilities.vpn, "selectedProvider", {
        get: () => _selected,
        set: v => { if (v === _selected) return; _selected = v; onSelectedProviderChanged(ctx); },
    });

    const api = { root, config, ctx, clock, statusProc, connectProc, disconnectProc, statusCheckTimer };
    // Component.onCompleted
    root.ensureSelection();
    if (root.selectedProvider.length > 0) {
        root.autoConnectPending = config.utilities.vpn.enabled;
        statusCheckTimer.start();
    }
    return api;
}

const scenario = process.argv[3];
const clock = makeClock();
let ts = scenario === "first-status-switch-offline" ? "Stopped" : "Running";
let wg = "down";
const runStatus = cmd => cmd[0] === "tailscale"
    ? { stdout: JSON.stringify({ BackendState: ts, Peer: {} }), stderr: "", exit: 0 }
    : { stdout: wg === "up" ? "4: wg0: <POINTOPOINT,NOARP,UP,LOWER_UP>" : "1: lo: <LOOPBACK,UP>", stderr: "", exit: 0 };
const v = buildVpn({
    clock, enabled: true,
    statusDuration: scenario === "swallow" ? 4500 : 1500,
    runStatus,
    runConnect: cmd => {
        if (cmd[0] === "tailscale") ts = "Running";
        else wg = "up";
        return { stdout: "Success.", stderr: "", exit: 0 };
    },
    runDisconnect: cmd => {
        if (cmd[0] === "tailscale") ts = "Stopped";
        else wg = "down";
        return { stdout: "", stderr: "", exit: 0 };
    },
});
const fail = (msg) => { console.error("FAIL:", msg); process.exit(1); };
const eq = (got, want, msg) => { if (got !== want) fail(`${msg} (expected ${JSON.stringify(want)}, got ${JSON.stringify(got)})`); };

if (scenario === "disable") {
    // enabled=true, tailscale Running; first status check settles -> connected
    clock.advanceTo(2200);
    eq(v.root.connected, true, "initial status must report connected");
    eq(v.config.utilities.vpn.enabled, true, "enabled mirrors connected");

    // A periodic status poll (NetworkPage's 5s timer) starts and captures "Running"
    // before the user clicks the toggle.
    v.root.checkStatus();
    clock.advanceTo(2300);

    // User disables; tailscale down finishes 50ms later; the post-disconnect check
    // (500ms after exit) lands while the poll is still in flight and must not be lost.
    v.root.toggle();
    eq(v.root.disconnecting, true, "disconnect must mark the state as disconnecting");

    // Poll returns stale "Running" after the VPN is already Stopped.
    clock.advanceTo(8000);
    eq(v.root.connected, false, "a stale status must not keep connected=true after the user disabled the VPN");
    eq(v.config.utilities.vpn.enabled, false, "enabled must follow the real state");
    eq(v.root.disconnecting, false, "disconnect must have completed");

    // No further polling happens (settings window closed) - state must already be right.
    clock.advanceTo(30000);
    eq(v.root.connected, false, "state must stay disconnected without any more polls");
    eq(v.config.utilities.vpn.enabled, false, "enabled must stay false");
} else if (scenario === "swallow") {
    // Same race, but the post-disconnect check is swallowed while a slow status
    // query is still running -> without a queued re-check connected stays true forever.
    clock.advanceTo(5000);
    eq(v.root.connected, true, "initial status must report connected");

    v.root.checkStatus();          // poll starts at ~5000, takes 4500ms
    clock.advanceTo(5100);
    v.root.toggle();               // down at 5100..5150; statusCheckTimer fires ~5650 while poll busy
    clock.advanceTo(16000);
    eq(v.root.connected, false, "the post-disconnect check must run even when a status query was in flight");
    eq(v.config.utilities.vpn.enabled, false, "enabled must follow the real state");
} else if (scenario === "first-status-off") {
    // enabled=true (the VPN was left on), tailscale Running, and the singleton was
    // just created: the first status check is still in flight. The UI shows the
    // toggle as on because it reflects the persisted intent, and the user clicks it
    // off before the status comes back. It must end disconnected, not connect.
    clock.advanceTo(1000);                       // 500ms timer started a query; result not back yet
    eq(v.root.connected, false, "status still unknown");
    eq(v.root.autoConnectPending, true, "auto-connect is still pending");

    v.root.toggle();                             // user clicks the switch (it looked on)
    clock.advanceTo(12000);
    eq(v.root.connected, false, "disabling during the first status check must leave the VPN off");
    eq(v.config.utilities.vpn.enabled, false, "enabled must be false after the user turned the VPN off");
    eq(v.root.connecting, false, "must not be left connecting");
} else if (scenario === "first-status-switch") {
    // Same unknown window, but the user clicks another provider row to switch.
    // The old provider must be disconnected first, then the new one connected.
    clock.advanceTo(1000);
    eq(v.root.autoConnectPending, true, "auto-connect is still pending");

    v.root.setActiveProvider(1);                // wireguard
    clock.advanceTo(20000);
    eq(v.config.utilities.vpn.selectedProvider, "wg1", "the switch must select the new provider");
    eq(v.root.connected, true, "the new provider must end up connected");
    eq(ts, "Stopped", "the old provider must have been disconnected before switching");
    eq(wg, "up", "the new provider was never brought up");
} else if (scenario === "first-status-switch-offline") {
    // enabled=true in config but the VPN is actually down when the singleton is
    // created. A switch request in that window must still pick the new provider
    // and connect it.
    clock.advanceTo(1000);
    eq(v.root.autoConnectPending, true, "auto-connect is still pending");

    v.root.setActiveProvider(1);                // wireguard
    clock.advanceTo(20000);
    eq(v.config.utilities.vpn.selectedProvider, "wg1", "the switch must select the new provider");
    eq(v.root.pendingSwitchProvider, "", "the switch must not be left pending");
    eq(wg, "up", "the new provider must be connected");
    eq(v.root.connected, true, "the new provider must report connected");
}
process.exit(0);
EOF
    if timeout 15 node "$harness" "$VPN" "$scenario"; then
        rm -f "$harness"
        return 0
    fi
    rm -f "$harness"
    return 1
}

test_a_stale_status_must_not_keep_the_vpn_on_after_disable() {
    have_node || { skip_test "node is not installed"; return 0; }
    run_vpn_harness disable || fail "disabling the VPN during an in-flight status poll leaves it showing connected"
}

test_a_post_disconnect_check_must_not_be_dropped_while_a_query_is_in_flight() {
    have_node || { skip_test "node is not installed"; return 0; }
    run_vpn_harness swallow || fail "the post-disconnect status check is dropped when a query is already running"
}

test_turning_off_before_the_first_status_does_not_reconnect() {
    have_node || { skip_test "node is not installed"; return 0; }
    run_vpn_harness first-status-off || fail "a click on the toggle before the first status result connects the VPN instead of disabling it"
}

test_switching_before_the_first_status_disconnects_the_old_provider() {
    have_node || { skip_test "node is not installed"; return 0; }
    run_vpn_harness first-status-switch || fail "a provider switch before the first status result selects the new provider without disconnecting the old one"
}

test_switching_before_the_first_status_when_the_vpn_is_down_still_connects_the_new_provider() {
    have_node || { skip_test "node is not installed"; return 0; }
    run_vpn_harness first-status-switch-offline || fail "a provider switch before the first status result is left pending when the VPN is actually down"
}

test_vpn_switches_show_the_pending_intent_until_the_first_status() {
    assert_file_contains "$REPO_ROOT/shell/modules/nexus/pages/NetworkPage.qml" \
        'checked: VPN.connected || VPN.autoConnectPending' \
        "the settings toggle must show the VPN as on while the first status check is pending"
    assert_file_contains "$REPO_ROOT/shell/modules/utilities/cards/Toggles.qml" \
        'checked: (VPN.connected || VPN.autoConnectPending) &&' \
        "the quick toggle must show the same pending intent as the settings toggle"
}

run_tests
