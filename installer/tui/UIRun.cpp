#include "UIInternal.hpp"
#include "Auth.hpp"
#include "Canvas.hpp"
#include "Globals.hpp"
#include "Input.hpp"
#include "Model.hpp"
#include "Sudo.hpp"
#include "Term.hpp"
#include "Theme.hpp"

#include <algorithm>
#include <cerrno>
#include <chrono>
#include <csignal>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <poll.h>
#include <sstream>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

namespace UI {
using namespace Detail;

void draw_run(AppContext& app, const RunSnapshot& snapshot) {
    refresh_size(app);
    if (app.caps.width < kMinWidth || app.caps.height < kMinHeight) {
        draw_too_small(app);
        return;
    }
    Canvas canvas(app.caps.width, app.caps.height);
    std::string footer = "L log   ? help   Ctrl+C cancel";
    if (snapshot.pending_cancel)
        footer = "Finishing current step, then stopping...   L log";
    draw_chrome(app, canvas, snapshot.paused ? "RUN PAUSED" : "RUNNING", footer);
    int x = 3, y = 2;
    int w = canvas.width() - 6;
    int total = static_cast<int>(snapshot.steps.size());
    int completed = 0;
    for (const auto& step : snapshot.steps) {
        if (step.status == "OK" || step.status == "WARN" || step.status == "FAILED" ||
            step.status == "SKIPPED" || step.status == "IGNORED")
            ++completed;
    }
    int bar_w = std::min(28, std::max(8, w - 48));
    int filled = total > 0 ? completed * bar_w / total : 0;
    filled = std::clamp(filled, 0, bar_w);
    bool arrow = filled < bar_w;
    std::string bar = "[" + std::string(static_cast<size_t>(filled), '=') +
                      (arrow ? ">" : "") +
                      std::string(static_cast<size_t>(std::max(0, bar_w - filled - (arrow ? 1 : 0))),
                                  ' ') +
                      "]";
    std::string progress = bar + " " + std::to_string(completed) + "/" + std::to_string(total);
    progress += "   elapsed " + Model::format_duration(snapshot.elapsed_seconds);
    if (snapshot.estimate_seconds > 0)
        progress += "   ETA " + Model::format_duration(std::max(0.0, snapshot.estimate_seconds - snapshot.elapsed_seconds));
    canvas.put(x, y++, CanvasUtil::fit_text(progress, w), Role::Primary, Role::Surface, AttrBold);
    y++;
    int list_h = canvas.height() - y - 5;
    std::vector<std::pair<std::string, std::pair<Role, std::string>>> rows;
    for (const auto& step : snapshot.steps) {
        Role role = status_role(step.status);
        std::string glyph = app.theme.status_glyph(step.status);
        if (step.status == "RUNNING") {
            glyph = app.theme.spinner(snapshot.spinner_frame % 4);
            role = Role::Primary;
        }
        std::string name = step.name;
        std::string status = status_label(step.status);
        rows.push_back({glyph + " " + name, {role, status}});
    }
    int focus = std::clamp(static_cast<int>(snapshot.current_index), 0, std::max(0, total - 1));
    int scroll = 0;
    if (static_cast<int>(rows.size()) > list_h && focus >= list_h)
        scroll = focus - list_h + 1;
    for (int r = 0; r < list_h && scroll + r < static_cast<int>(rows.size()); ++r) {
        int idx = scroll + r;
        bool current = idx == focus && !snapshot.paused;
        std::string line = "  " + rows[static_cast<size_t>(idx)].first;
        int attr = current ? AttrBold : AttrNone;
        canvas.put(x, y + r, CanvasUtil::fit_text(line, w - 12), rows[static_cast<size_t>(idx)].second.first,
                   Role::Surface, attr);
        std::string label = rows[static_cast<size_t>(idx)].second.second;
        canvas.put(canvas.width() - 4 - static_cast<int>(label.size()), y + r, label,
                   rows[static_cast<size_t>(idx)].second.first, Role::Surface);
    }
    int detail_y = canvas.height() - 5;
    if (snapshot.paused) {
        canvas.fill(2, detail_y - 1, canvas.width() - 4, 3, Role::OnAccent, Role::Warn, " ");
        canvas.put(4, detail_y - 1, "PAUSED — press Enter to resume, L to view the log, Ctrl+C to cancel",
                   Role::OnAccent, Role::Warn, AttrBold);
    } else if (!snapshot.detail.empty()) {
        canvas.put(x, detail_y, CanvasUtil::fit_text(snapshot.detail, w), Role::Muted,
                   Role::Surface);
    }
    blit(app, canvas);
}

std::string failure_card(AppContext& app, const FailureInfo& info) {
    const std::vector<std::string> actions = {"Retry", "Skip", "Ignore", "Stop"};
    const std::vector<std::string> descriptions = {
        "Run this step again from the beginning.",
        "Mark this step skipped and continue with the remaining steps.",
        "Continue and record this step as ignored.",
        "Stop here; completed work and this log are preserved.",
    };
    int selected = 0;
    while (!g_quit) {
        refresh_size(app);
        if (!ensure_size(app))
            return "paused";
        Canvas canvas(app.caps.width, app.caps.height);
        int w = std::min(canvas.width() - 6, 92);
        int h = std::min(canvas.height() - 4, 26);
        int bx = (canvas.width() - w) / 2;
        int by = (canvas.height() - h) / 2;
        draw_chrome(app, canvas, "FAILED", "Left/Right choose   Enter confirm   Esc pause");
        canvas.box(bx, by, w, h, "STEP FAILED", Role::Error, Role::Panel, Role::Error,
                   app.theme.unicode());
        int row = by + 2;
        canvas.put(bx + 2, row++, "Step: " + info.step_name, Role::Error, Role::Panel, AttrBold);
        canvas.put(bx + 2, row++, CanvasUtil::fit_text("Script: " + info.script_path, w - 4),
                   Role::Muted, Role::Panel);
        row++;
        canvas.put(bx + 2, row++, "Last output:", Role::Error, Role::Panel);
        row += canvas.put_wrapped(bx + 2, row, w - 4, 6, info.error_detail, Role::Foreground,
                                  Role::Panel);
        row++;
        canvas.put(bx + 2, row++, CanvasUtil::fit_text("Log: " + info.log_path, w - 4), Role::Muted,
                   Role::Panel);
        if (!info.backup_path.empty())
            canvas.put(bx + 2, row++,
                       CanvasUtil::fit_text("Backup: " + info.backup_path, w - 4), Role::Muted,
                       Role::Panel);
        if (!info.repro_command.empty())
            canvas.put(bx + 2, row++,
                       CanvasUtil::fit_text("Reproduce: " + info.repro_command, w - 4),
                       Role::Secondary, Role::Panel);
        int opt_y = by + h - 4;
        for (size_t i = 0; i < actions.size(); ++i) {
            bool active = static_cast<int>(i) == selected;
            std::string label = (active ? app.theme.glyph("arrow") : " ") + " " + actions[i];
            canvas.put(bx + 3 + static_cast<int>(i) * 16, opt_y, label,
                       active ? Role::Primary : Role::Muted, Role::Panel,
                       active ? AttrBold : AttrNone);
        }
        canvas.put(bx + 2, by + h - 2,
                   CanvasUtil::fit_text(descriptions[static_cast<size_t>(selected)], w - 4),
                   Role::Secondary, Role::Panel);
        blit(app, canvas);
        std::string key = normalize_key(app, Input::wait_key());
        if (key.empty())
            continue;
        if (key == "KEY_left")
            selected = std::max(0, selected - 1);
        else if (key == "KEY_right")
            selected = std::min(static_cast<int>(actions.size()) - 1, selected + 1);
        else if (key.size() == 1 && key[0] >= '1' && key[0] <= '4')
            selected = key[0] - '1';
        else if (key == "enter" || key == " ") {
            if (selected == 0)
                return "retry";
            if (selected == 1)
                return "skip";
            if (selected == 2)
                return "ignore";
            return "stop";
        } else if (key == "escape" || key == "ctrl_c")
            return "paused";
    }
    return "paused";
}

std::string paused_screen(AppContext& app, const FailureInfo& info) {
    while (!g_quit) {
        refresh_size(app);
        if (!ensure_size(app))
            return "stop";
        Canvas canvas(app.caps.width, app.caps.height);
        draw_chrome(app, canvas, "RUN PAUSED", "Enter resume card   L log   Ctrl+C stop");
        int bx = (canvas.width() - 66) / 2;
        int by = canvas.height() / 2 - 4;
        canvas.box(bx, by, 66, 9, "PAUSED", Role::Warn, Role::Panel, Role::Warn,
                   app.theme.unicode());
        canvas.put(bx + 2, by + 2, "The run is paused after a failed step:", Role::Foreground,
                   Role::Panel);
        canvas.put(bx + 2, by + 3, CanvasUtil::fit_text(info.step_name, 62), Role::Error, Role::Panel,
                   AttrBold);
        canvas.put_wrapped(bx + 2, by + 5, 62, 2,
                           "Enter reopens the failure card. Nothing else happens until you choose.",
                           Role::Secondary, Role::Panel);
        blit(app, canvas);
        std::string key = normalize_key(app, Input::wait_key());
        if (key.empty())
            continue;
        if (key == "enter" || key == "f")
            return "resume";
        if (key == "l" || key == "L")
            run_log_view(app, info.log_path);
        else if (key == "ctrl_c")
            return "stop";
        else if (key == "escape")
            return "stop";
    }
    return "stop";
}

std::string cancel_card(AppContext& app) {
    std::vector<std::string> options = {"Keep running", "Stop after this step", "Stop now"};
    std::vector<std::string> helps = {
        "Return to the run.",
        "Let the current step finish, save progress, and stop before the next step.",
        "Terminate the current step now; completed work and the log are preserved.",
    };
    int selected = 0;
    while (!g_quit) {
        refresh_size(app);
        if (!ensure_size(app))
            return "continue";
        Canvas canvas(app.caps.width, app.caps.height);
        draw_chrome(app, canvas, "CANCEL", "Left/Right choose   Enter confirm   Esc keep running");
        int w = 66, h = 12;
        int bx = (canvas.width() - w) / 2;
        int by = (canvas.height() - h) / 2;
        canvas.box(bx, by, w, h, "STOP INSTALLATION?", Role::Warn, Role::Panel, Role::Warn,
                   app.theme.unicode());
        canvas.put_wrapped(bx + 2, by + 2, w - 4, 2,
                           "Stopping leaves completed steps in place and keeps the log.", Role::Foreground,
                           Role::Panel);
        for (size_t i = 0; i < options.size(); ++i) {
            bool active = static_cast<int>(i) == selected;
            std::string label = (active ? app.theme.glyph("arrow") : " ") + " " + options[i];
            canvas.put(bx + 3, by + 4 + static_cast<int>(i), label,
                       active ? Role::Primary : Role::Foreground, Role::Panel,
                       active ? AttrBold : AttrNone);
        }
        canvas.put_wrapped(bx + 2, by + h - 2, w - 4, 1, helps[static_cast<size_t>(selected)],
                           Role::Secondary, Role::Panel);
        blit(app, canvas);
        std::string key = normalize_key(app, Input::wait_key());
        if (key.empty())
            continue;
        if (key == "KEY_left" || key == "KEY_right") {
            selected = (selected + (key == "KEY_right" ? 1 : -1) + 3) % 3;
        } else if (key == "KEY_up")
            selected = std::max(0, selected - 1);
        else if (key == "KEY_down")
            selected = std::min(2, selected + 1);
        else if (key.size() == 1 && key[0] >= '1' && key[0] <= '3')
            selected = key[0] - '1';
        else if (key == "enter" || key == " ") {
            if (selected == 0)
                return "continue";
            if (selected == 1)
                return "after_step";
            return "abort";
        } else if (key == "escape")
            return "continue";
        else if (key == "ctrl_c" || key == "signal_interrupt")
            return "abort";
    }
    return "abort";
}

void run_log_view(AppContext& app, const std::string& log_path) {
    long top = 0;
    bool follow = true;
    std::vector<std::string> lines;
    while (!g_quit) {
        refresh_size(app);
        if (!ensure_size(app))
            return;
        lines = read_log_tail(log_path, 5000);
        int show = std::max(1, app.caps.height - 6);
        long max_top = std::max(0L, static_cast<long>(lines.size()) - show);
        if (follow)
            top = max_top;
        top = std::clamp(top, 0L, max_top);
        Canvas canvas(app.caps.width, app.caps.height);
        draw_chrome(app, canvas, "LOG",
                    std::string(follow ? "Following" : "Paused") +
                        "   Up/Down/PgUp/PgDn scroll   n/p issues   L/Esc close");
        canvas.draw_log(2, 2, canvas.width() - 4, show, lines, top, app.theme, Role::Surface);
        if (max_top > 0)
            canvas.put(canvas.width() - 8, canvas.height() - 3,
                       std::to_string(top) + "/" + std::to_string(max_top), Role::Muted,
                       Role::Container);
        blit(app, canvas);
        std::string key = normalize_key(app, Input::wait_key(follow ? 150 : -1));
        if (key.empty())
            continue;
        if (key == "l" || key == "L" || key == "escape")
            return;
        if (key == "ctrl_c" || key == "signal_interrupt")
            return;
        if (key == "KEY_up" || key == "k") {
            follow = false;
            top = std::max(0L, top - 1);
        } else if (key == "KEY_down" || key == "j") {
            if (!follow) {
                if (top < max_top)
                    ++top;
                if (top >= max_top)
                    follow = true;
            }
        } else if (key == "KEY_page_up") {
            follow = false;
            top = std::max(0L, top - show);
        } else if (key == "KEY_page_down") {
            if (!follow) {
                top = std::min(max_top, top + show);
                if (top >= max_top)
                    follow = true;
            }
        } else if (key == "KEY_home") {
            follow = false;
            top = 0;
        } else if (key == "KEY_end") {
            follow = true;
        } else if (key == "n" || key == "N" || key == "p" || key == "P") {
            long target = -1;
            if (key == "n" || key == "N") {
                for (long i = top + 1; i < static_cast<long>(lines.size()); ++i)
                    if (lines[static_cast<size_t>(i)].find("[ERR]") != std::string::npos ||
                        lines[static_cast<size_t>(i)].find("[WARN]") != std::string::npos ||
                        lines[static_cast<size_t>(i)].find("[FATAL]") != std::string::npos) {
                        target = i;
                        break;
                    }
            } else {
                for (long i = top - 1; i >= 0; --i)
                    if (lines[static_cast<size_t>(i)].find("[ERR]") != std::string::npos ||
                        lines[static_cast<size_t>(i)].find("[WARN]") != std::string::npos ||
                        lines[static_cast<size_t>(i)].find("[FATAL]") != std::string::npos) {
                        target = i;
                        break;
                    }
            }
            if (target >= 0) {
                follow = false;
                top = std::max(0L, target - show / 2);
            }
        }
    }
}
} // namespace UI
