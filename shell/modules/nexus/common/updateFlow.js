.pragma library

var dayMs = 86400000;

function num(value, fallback) {
    return typeof value === "number" && isFinite(value) ? value : (fallback === undefined ? 0 : fallback);
}

function holdUntil(input) {
    if (!input.versionMode || input.security)
        return 0;
    const days = num(input.holdDays);
    const released = num(input.latestDateMs);
    if (days <= 0 || released <= 0)
        return 0;
    return released + days * dayMs;
}

function heldUntil(input) {
    const until = holdUntil(input);
    return until > num(input.now) ? until : 0;
}

function deferralApplies(input) {
    const until = num(input.deferredUntilMs);
    if (until <= num(input.now))
        return false;
    return input.deferredTarget === "" || input.deferredTarget === undefined || input.deferredTarget === input.targetId;
}

function phaseOf(input) {
    const handoff = input.handoff || "none";
    const progressFresh = num(input.progressTotal) > 0 && num(input.now) - num(input.progressAtMs) < 60000;

    if (handoff === "pending" && !progressFresh)
        return "starting";
    if (handoff !== "none" || progressFresh)
        return "applying";
    if (input.resultStatus === "rolled-back")
        return "rolledback";
    if (input.verifyStatus === "failed")
        return "failed";
    if (input.resultStatus === "failed")
        return "failed";
    if (input.resultStatus === "ok")
        return input.resultLogout ? "reload" : "succeeded";
    if (input.staged)
        return "downloaded";
    if (input.checking)
        return "checking";
    if (input.checkFailed)
        return "unknown";
    if (!input.hasUpdate) {
        if (input.offBranch)
            return "local";
        if (!input.checkingEnabled)
            return "checkingOff";
        return input.versionKnown ? "idle" : "versionUnknown";
    }
    if (deferralApplies(input))
        return "deferred";
    if (heldUntil(input) > 0)
        return "held";
    return "available";
}

function urgencyOf(input) {
    return input.security ? "immediate" : "normal";
}

function stagesFor(input, phase) {
    const states = {
        download: "pending",
        install: "pending",
        restart: "pending"
    };
    if (phase === "downloaded") {
        states.download = "done";
    } else if (phase === "starting" || phase === "applying") {
        states.download = input.staged ? "done" : "skipped";
        states.install = "active";
    } else if (phase === "reload") {
        states.download = "done";
        states.install = "done";
        states.restart = "active";
    } else if (phase === "succeeded") {
        states.download = "done";
        states.install = "done";
        states.restart = "done";
    } else if (phase === "failed") {
        states.download = "done";
        states.install = "failed";
    } else if (phase === "rolledback") {
        states.download = "done";
        states.install = "failed";
        states.restart = "done";
    }
    return [
        { key: "download", state: states.download },
        { key: "install", state: states.install },
        { key: "restart", state: states.restart }
    ];
}

function derive(input) {
    const phase = phaseOf(input);
    const held = heldUntil(input);

    return {
        phase: phase,
        urgency: urgencyOf(input),
        heldUntilMs: held,
        stages: stagesFor(input, phase),
        showProgress: phase === "starting" || phase === "applying",
        progressFraction: num(input.progressTotal) > 0 ? Math.min(1, num(input.progressIndex) / num(input.progressTotal)) : 0,
        canDefer: !!input.hasUpdate && phase !== "starting" && phase !== "applying"
    };
}
