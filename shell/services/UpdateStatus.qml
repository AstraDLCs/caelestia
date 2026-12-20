pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.services
import "../modules/nexus/common/updateFlow.js" as UpdateFlow

Singleton {
    id: root

    property double now: Date.now()

    readonly property var current: root.describe(null, false)

    function action(key, label, icon): var {
        return {
            key: key,
            label: label,
            icon: icon
        };
    }

    function card(icon, title, detail, primary, secondary, extra): var {
        const result = {
            icon: icon,
            title: title,
            detail: detail,
            primary: primary === undefined ? null : primary,
            secondary: secondary === undefined ? null : secondary,
            chip: null,
            footnote: "",
            sentence: "",
            progress: 0,
            danger: false,
            dismissible: false,
            highlight: false
        };
        if (extra !== undefined) {
            for (const key in extra)
                result[key] = extra[key];
        }
        return result;
    }

    function formatDuration(ms: real): string {
        const seconds = Math.max(0, Math.floor(ms / 1000));
        if (seconds < 60)
            return qsTr("less than a minute");
        const minutes = Math.floor(seconds / 60);
        if (minutes < 60)
            return qsTr("%1 min").arg(minutes);
        const hours = Math.floor(minutes / 60);
        if (hours < 24)
            return qsTr("%1 h").arg(hours);
        return qsTr("%1 d").arg(Math.floor(hours / 24));
    }

    function versionText(): string {
        const version = UpdateChecker.currentVersion;
        return version === "unknown" || version === "" ? "" : version;
    }

    function checkFreshness(): string {
        if (UpdateChecker.checkingUpdates)
            return qsTr("Checking now");
        if (!UpdateChecker.everChecked)
            return UpdateChecker.checkFailed ? qsTr("The check failed") : qsTr("No check has finished yet");
        if (UpdateChecker.checkFailed)
            return qsTr("Can't reach GitHub · last good check %1 ago").arg(root.formatDuration(root.now - UpdateChecker.lastCheckSuccessMs));
        const parts = [qsTr("Checked %1 ago").arg(root.formatDuration(root.now - UpdateChecker.lastCheckSuccessMs))];
        if (UpdateChecker.checkingEnabled && UpdateChecker.handoff === UpdateChecker.Handoff.None)
            parts.push(qsTr("next in %1").arg(root.formatDuration(UpdateChecker.lastCheckSuccessMs + UpdateChecker.checkIntervalMs - root.now)));
        return parts.join(" · ");
    }

    function baseDetail(): string {
        const parts = [];
        const version = root.versionText();
        if (version !== "")
            parts.push(version);
        if (UpdateChecker.checkFailed) {
            parts.push(UpdateChecker.everChecked ? qsTr("last success %1 ago").arg(root.formatDuration(root.now - UpdateChecker.lastCheckSuccessMs)) : qsTr("never checked successfully"));
            parts.push(UpdateChecker.checkError);
            return parts.join(" · ");
        }
        parts.push(root.checkFreshness());
        return parts.join(" · ");
    }

    function latestVersion(): string {
        const versions = UpdateChecker.availableVersions;
        return versions.length > 0 ? versions[0].replace(/^v/i, "") : "";
    }

    function newestCommitText(): string {
        const newest = UpdateChecker.newestIdentity;
        if (newest === null || newest === undefined)
            return qsTr("The newest commit isn't readable yet");
        const parts = [UpdateChecker.checkFailed ? qsTr("Newest known %1").arg(newest.short) : qsTr("Newest %1").arg(newest.short)];
        if (newest.subject !== "")
            parts.push(newest.subject);
        if (newest.dateMs > 0)
            parts.push(qsTr("committed %1 ago").arg(root.formatDuration(root.now - newest.dateMs)));
        return parts.join(" · ");
    }

    /// The newest build, named the way its channel talks: a release number or a commit.
    function newestText(): string {
        if (!UpdateChecker.versionSummaryMode)
            return root.newestCommitText();
        const tag = UpdateChecker.latestTag.replace(/^v/i, "");
        if (tag === "")
            return "";
        const parts = [qsTr("Newest %1").arg(tag)];
        if (UpdateChecker.latestReleaseMs > 0)
            parts.push(qsTr("%1 ago").arg(root.formatDuration(root.now - UpdateChecker.latestReleaseMs)));
        return parts.join(" · ");
    }

    /// What the reader is running and what is on offer, named the same way on every surface.
    function identityPair(): var {
        if (UpdateChecker.versionSummaryMode) {
            return {
                versionMode: true,
                from: root.versionText(),
                to: UpdateChecker.latestTag.replace(/^v/i, ""),
                channel: UpdateChecker.currentBranch
            };
        }
        const installed = UpdateChecker.installedIdentity;
        const newest = UpdateChecker.newestIdentity;
        return {
            versionMode: false,
            from: installed !== null && installed !== undefined ? installed.short : "",
            to: newest !== null && newest !== undefined ? newest.short : "",
            channel: UpdateChecker.currentBranch
        };
    }

    function selectionTitle(state, label, subject): string {
        if (state === "past")
            return qsTr("Restore %1?").arg(label);
        if (state === "current")
            return qsTr("Reinstall %1?").arg(label);
        if (subject !== undefined && subject !== "")
            return qsTr("Install %1?").arg(label);
        return qsTr("Update to %1?").arg(label);
    }

    function selectionAction(state, label): var {
        if (state === "past")
            return root.action("restore", qsTr("Restore %1").arg(label), "history");
        if (state === "current")
            return root.action("reinstall", qsTr("Reinstall %1").arg(label), "replay");
        return root.action("install", qsTr("Update to %1").arg(label), "system_update_alt");
    }

    function afterwardsText(): string {
        return UpdateChecker.packagedUpdate ? qsTr("also upgrades system packages") : qsTr("the shell restarts or asks you to log out");
    }

    function selectionDetail(state, subject): string {
        const parts = [];
        if (subject !== undefined && subject !== "")
            parts.push(subject);
        const version = root.versionText();
        if (version !== "")
            parts.push(qsTr("From %1").arg(version));
        if (state === "past")
            parts.push(qsTr("older version"));
        parts.push(qsTr("settings are backed up"));
        parts.push(root.afterwardsText());
        return parts.join(" · ");
    }

    function selectionIcon(state): string {
        if (state === "past")
            return "history";
        if (state === "current")
            return "replay";
        return "system_update_alt";
    }

    function flowInput(selection, launchFailed): var {
        return Object.assign({}, UpdateChecker.flowState, {
            now: root.now,
            holdDays: GlobalConfig.general.updates.holdDays,
            targetId: selection !== null && selection !== undefined ? selection.id : UpdateChecker.updateTarget
        });
    }

    function withFlow(card, flow): var {
        card.phase = flow.phase;
        card.urgency = flow.urgency;
        card.stages = flow.stages;
        card.showProgress = flow.showProgress;
        card.canDefer = flow.canDefer;
        card.heldUntilMs = flow.heldUntilMs;
        card.attention = flow.phase === "downloaded" || flow.phase === "reload" || flow.phase === "failed";
        if (flow.progressFraction > 0)
            card.progress = flow.progressFraction;
        return card;
    }

    function dayText(ms): string {
        return ms > 0 ? Time.locale.toString(new Date(ms), "ddd d MMM") : "";
    }

    function installedLabel(): string {
        const label = UpdateChecker.lastResultLabel;
        if (/^v?\d/.test(label))
            return label.replace(/^v/i, "");
        return root.latestVersion();
    }

    function doneAction(): var {
        return root.action("dismissResult", qsTr("Done"), "check");
    }

    function footnoteText(): string {
        return UpdateChecker.packagedUpdate ? qsTr("Your package manager handles the install") : qsTr("Settings are backed up · undo available");
    }

    function describe(selection, launchFailed): var {
        const flow = UpdateFlow.derive(root.flowInput(selection, launchFailed));
        const latest = root.latestVersion();
        const label = root.installedLabel();
        const terminalAction = root.action("terminal", qsTr("Run in terminal"), "open_in_new");
        const detailsAction = root.action("details", qsTr("Details"), "info");
        const version = root.versionText();

        if (launchFailed) {
            return root.withFlow(root.card("error", qsTr("Couldn't start the update"), qsTr("The update didn't start. You can run it in a terminal instead."), terminalAction, root.action("copy", qsTr("Copy command"), "content_copy"), {
                danger: true
            }), flow);
        }

        if (flow.phase === "applying") {
            const fresh = UpdateChecker.progressTotal > 0 && root.now - UpdateChecker.progressAtMs < 60000;
            const title = latest !== "" ? qsTr("Installing Caelestia %1").arg(latest) : qsTr("Installing the update");
            return root.withFlow(root.card("sync", title, qsTr("You can keep using the desktop while it runs"), null, terminalAction, {
                sentence: fresh ? UpdateChecker.progressText : qsTr("Working in the background"),
                highlight: true
            }), flow);
        }

        if (flow.phase === "starting") {
            return root.withFlow(root.card("sync", qsTr("Starting the update…"), qsTr("Waiting for permission"), null, terminalAction, {
                sentence: "",
                highlight: true
            }), flow);
        }

        if (flow.phase === "reload") {
            const title = label !== "" ? qsTr("Caelestia %1 is installed").arg(label) : qsTr("Update installed");
            return root.withFlow(root.card("restart_alt", title, qsTr("Log out and back in to finish"), root.action("logout", qsTr("Log out now"), "logout"), detailsAction, {}), flow);
        }

        if (flow.phase === "rolledback") {
            const detail = version !== "" ? qsTr("The new version didn't check out. Caelestia %1 is running again").arg(version) : qsTr("The new version didn't check out, so the previous one was restored");
            return root.withFlow(root.card("history", qsTr("Previous version restored"), detail, null, root.doneAction(), {}), flow);
        }

        if (flow.phase === "failed") {
            const check = UpdateChecker.verifyCheck !== "" ? qsTr("Stopped at verification (%1). Your previous version is still installed.").arg(UpdateChecker.verifyCheck) : qsTr("Your previous version is still installed. Try again, or read the details.");
            return root.withFlow(root.card("error", qsTr("The update didn't finish"), check, root.action("install", qsTr("Try again"), "refresh"), detailsAction, {
                danger: true
            }), flow);
        }

        if (flow.phase === "succeeded") {
            const detail = version !== "" ? qsTr("Caelestia %1 is running").arg(version) : qsTr("The update is running");
            return root.withFlow(root.card("check_circle", qsTr("Update installed"), detail, null, root.doneAction(), {}), flow);
        }

        if (flow.phase === "downloaded") {
            const detail = latest !== "" ? qsTr("Caelestia %1 is downloaded").arg(latest) : qsTr("The update is downloaded");
            return root.withFlow(root.card("download_done", qsTr("Ready to install"), detail, root.action("install", qsTr("Restart & install"), "system_update_alt"), root.action("defer", qsTr("Later"), "schedule"), {
                footnote: root.footnoteText(),
                highlight: true
            }), flow);
        }

        if (flow.phase === "checking") {
            return root.withFlow(root.card("sync", qsTr("Checking for updates…"), root.baseDetail(), null, null), flow);
        }

        if (flow.phase === "unknown") {
            return root.withFlow(root.card("cloud_off", qsTr("Can't check for updates"), root.baseDetail(), root.action("check", qsTr("Try again"), "refresh"), detailsAction, {
                highlight: true
            }), flow);
        }

        if (flow.phase === "held") {
            const title = latest !== "" ? qsTr("Caelestia %1 is out").arg(latest) : qsTr("An update is waiting");
            const detail = qsTr("Released %1 ago · offered to you %2").arg(root.formatDuration(root.now - UpdateChecker.latestReleaseMs)).arg(root.dayText(flow.heldUntilMs));
            return root.withFlow(root.card("schedule", title, detail, root.action("install", qsTr("Install now"), "system_update_alt"), root.action("defer", qsTr("Later"), "schedule"), {
                footnote: root.footnoteText(),
                highlight: true
            }), flow);
        }

        if (flow.phase === "deferred") {
            const title = latest !== "" ? qsTr("Caelestia %1 is waiting").arg(latest) : qsTr("An update is waiting");
            return root.withFlow(root.card("schedule", title, qsTr("Back %1").arg(root.dayText(UpdateChecker.deferredUntilMs)), root.action("install", qsTr("Install now"), "system_update_alt"), root.action("check", qsTr("Check again"), "refresh"), {
                footnote: root.footnoteText(),
                highlight: true
            }), flow);
        }

        if (selection !== null && selection !== undefined) {
            const clear = root.action("clear", qsTr("Clear selection"), "close");
            const subject = selection.isRelease || selection.title === undefined ? "" : selection.title;
            return root.withFlow(root.card(root.selectionIcon(selection.state), root.selectionTitle(selection.state, selection.label, subject), root.selectionDetail(selection.state, subject), root.selectionAction(selection.state, selection.label), clear, {
                highlight: true
            }), flow);
        }

        if (flow.phase === "available") {
            const title = UpdateChecker.versionSummaryMode
                ? (latest !== "" ? qsTr("Caelestia %1 is available").arg(latest) : qsTr("An update is available"))
                : qsTr("%1 new commits on %2").arg(UpdateChecker.pendingCount).arg(UpdateChecker.currentBranch);
            const detail = UpdateChecker.versionSummaryMode && UpdateChecker.latestReleaseMs > 0
                ? qsTr("Released %1 ago").arg(root.formatDuration(root.now - UpdateChecker.latestReleaseMs))
                : root.newestCommitText();
            const primary = root.action("install", UpdateChecker.versionSummaryMode ? qsTr("Update now") : qsTr("Install newest"), "system_update_alt");
            const secondary = UpdateChecker.packagedUpdate && GlobalConfig.general.updates.autoStage
                ? root.action("stage", qsTr("Download first"), "download")
                : root.action("defer", qsTr("Later"), "schedule");
            return root.withFlow(root.card("update", title, detail, primary, secondary, {
                chip: flow.urgency === "immediate" ? {
                    label: qsTr("Security update")
                } : null,
                footnote: root.footnoteText(),
                highlight: true
            }), flow);
        }

        if (flow.phase === "local") {
            const identity = UpdateChecker.installedIdentity;
            const shortHash = identity !== null && identity !== undefined ? identity.short : "";
            const detail = shortHash !== ""
                ? qsTr("You're on %1, which isn't on %2").arg(shortHash).arg(UpdateChecker.currentBranch)
                : qsTr("This build isn't on %1, so there's nothing to compare").arg(UpdateChecker.currentBranch);
            return root.withFlow(root.card("build", qsTr("Development build"), detail, root.action("check", qsTr("Check again"), "refresh"), detailsAction, {}), flow);
        }

        if (flow.phase === "checkingOff") {
            return root.withFlow(root.card("sync_disabled", qsTr("Update checking is off"), root.baseDetail(), root.action("turnOn", qsTr("Turn on"), "sync"), null), flow);
        }

        if (flow.phase === "versionUnknown") {
            return root.withFlow(root.card("help", qsTr("Installed version unknown"), root.baseDetail(), root.action("check", qsTr("Check again"), "refresh"), null), flow);
        }

        return root.withFlow(root.card("check_circle", qsTr("You're up to date"), root.baseDetail(), null, root.action("check", qsTr("Check again"), "refresh")), flow);
    }

    Timer {
        interval: 15000
        repeat: true
        running: true
        onTriggered: root.now = Date.now()
    }
}
