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
        footer = "Finishing this step, then stopping...   L log";
    draw_chrome(app, canvas, snapshot.paused ? "RUN PAUSED" : "RUNNING", footer);

    Layout layout = layout_for(app);
    int col_w = std::min(layout.w, layout.wide ? 82 : 76);
    int col_x = centered_x(canvas.width(), col_w);
    int total = static_cast<int>(snapshot.steps.size());
    int completed = 0;
    for (const auto& step : snapshot.steps) {
        if (step.status == "OK" || step.status == "WARN" || step.status == "FAILED" ||
            step.status == "SKIPPED" || step.status == "IGNORED")
            ++completed;
    }
    int focus = std::clamp(static_cast<int>(snapshot.current_index), 0, std::max(0, total - 1));
    int y = layout.y;

    int bar_w = std::clamp(col_w - 14, 12, 52);
    int filled = total > 0 ? completed * bar_w / total : 0;
    filled = std::clamp(filled, 0, bar_w);
    std::string fill_glyph = app.theme.unicode() ? "█" : "#";
    std::string empty_glyph = app.theme.unicode() ? "░" : "-";
    std::string filled_str;
    std::string empty_str;
    for (int i = 0; i < bar_w; ++i)
        (i < filled ? filled_str : empty_str) += (i < filled ? fill_glyph : empty_glyph);
    canvas.put(col_x, y, filled_str, Role::Accent, Role::Surface);
    int fill_width = static_cast<int>(CanvasUtil::display_width(filled_str));
    canvas.put(col_x + fill_width, y, empty_str, Role::Rule, Role::Surface);
    int percent = total > 0 ? completed * 100 / total : 0;
    canvas.put(col_x + bar_w + 2, y, std::to_string(percent) + "%", Role::Primary, Role::Surface,
               AttrBold);
    y += 2;

    const Model::Step* current = total > 0 ? &snapshot.steps[static_cast<size_t>(focus)] : nullptr;
    int card_h = snapshot.detail.empty() ? 4 : 5;
    canvas.box(col_x, y, col_w, card_h, "", Role::Rule, Role::Panel, Role::Primary,
               app.theme.unicode());
    int cy = y + 1;
    {
        std::string spinner = app.theme.spinner(snapshot.spinner_frame % 4);
        std::string step_name = current ? current->name : "Preparing";
        canvas.put(col_x + 2, cy, spinner, Role::Accent, Role::Panel, AttrBold);
        canvas.put(col_x + 4, cy++, CanvasUtil::fit_text(step_name, col_w - 6), Role::Primary,
                   Role::Panel, AttrBold);
        std::string status_line = "Step " + std::to_string(std::min(focus + 1, std::max(1, total))) +
                                  " of " + std::to_string(total) + ui_dot(app) + "elapsed " +
                                  Model::format_duration(snapshot.elapsed_seconds);
        double eta = snapshot.estimate_seconds - snapshot.elapsed_seconds;
        if (eta >= 1.0)
            status_line += ui_dot(app) + "ETA " + Model::format_duration(eta);
        if (snapshot.paused)
            status_line += ui_dot(app) + "paused";
        if (snapshot.pending_cancel)
            status_line += ui_dot(app) + "stopping after this step";
        canvas.put(col_x + 4, cy++, CanvasUtil::fit_text(status_line, col_w - 6), Role::Muted,
                   Role::Panel);
        if (!snapshot.detail.empty())
            canvas.put(col_x + 4, cy, CanvasUtil::fit_text(snapshot.detail, col_w - 6), Role::Muted,
                       Role::Panel);
    }
    y += card_h + 1;

    int max_rows = std::max(3, canvas.height() - y - 4);
    int visible = std::min(total, std::min(max_rows, layout.tall ? 7 : 5));
    int start = std::clamp(focus - visible / 2, 0, std::max(0, total - visible));
    int end = std::min(total, start + visible);
    if (start > 0) {
        canvas.put(col_x + 2, y++, (app.theme.unicode() ? "↑ " : "^ ") + std::to_string(start) + " completed", Role::Muted,
                   Role::Surface);
    }
    for (int idx = start; idx < end; ++idx) {
        const Model::Step& step = snapshot.steps[static_cast<size_t>(idx)];
        Role role = status_role(step.status);
        std::string glyph = app.theme.status_glyph(step.status);
        if (step.status == "RUNNING" || (idx == focus && !snapshot.paused && step.status == "PENDING")) {
            glyph = app.theme.spinner(snapshot.spinner_frame % 4);
            role = Role::Primary;
        }
        bool active = idx == focus && !snapshot.paused;
        Role bg = active ? Role::Container : Role::Surface;
        Role text_role = active ? Role::OnAccent : (step.status == "PENDING" ? Role::Muted : Role::Foreground);
        if (active)
            canvas.fill(col_x, y, col_w, 1, Role::OnAccent, Role::Container);
        canvas.put(col_x + 1, y, glyph, active ? Role::Accent : role, bg, AttrBold);
        canvas.put(col_x + 3, y, CanvasUtil::fit_text(step.name, col_w - 15), text_role, bg,
                   active ? AttrBold : AttrNone);
        std::string label = status_label(step.status);
        int lx = col_x + col_w - static_cast<int>(CanvasUtil::display_width(label)) - 1;
        canvas.put(lx, y, label, text_role, bg);
        y++;
    }
    if (end < total)
        canvas.put(col_x + 2, y, (app.theme.unicode() ? "↓ " : "v ") + std::to_string(total - end) + " remaining", Role::Muted,
                   Role::Surface);

    if (snapshot.paused) {
        int py = canvas.height() - 3;
        canvas.fill(col_x, py, col_w, 1, Role::OnAccent, Role::Warn);
        canvas.put(col_x + 1, py,
                   CanvasUtil::fit_text("Paused " + ui_dash(app) +
                                            " Enter reopens the failure card " + ui_dash(app) +
                                            " L opens the log",
                                        col_w - 2),
                   Role::OnAccent, Role::Warn, AttrBold);
    }
    blit(app, canvas);
}

std::string failure_card(AppContext& app, const FailureInfo& info) {
    const std::vector<std::string> actions = {"Retry", "Skip", "Ignore", "Stop"};
    const std::vector<std::string> descriptions = {
        "Run this step again from the beginning.",
        "Skip this step and continue with the remaining steps.",
        "Continue and record this step as ignored.",
        "Stop here and keep completed work and the log.",
    };
    int selected = 0;
    while (!g_quit) {
        refresh_size(app);
        if (!ensure_size(app))
            return "paused";
        Canvas canvas(app.caps.width, app.caps.height);
        Layout layout = layout_for(app);
        draw_chrome(app, canvas, "FAILED", "Left/Right choose   Enter confirm   Esc pause");
        int w = std::min(layout.w, layout.wide ? 84 : 78);
        int h = std::min(layout.h, 22);
        int bx = centered_x(canvas.width(), w);
        int by = layout.y + std::max(0, (layout.h - h) / 2);
        canvas.box(bx, by, w, h, "Step failed", Role::Rule, Role::Panel, Role::Error,
                   app.theme.unicode());
        int row = by + 2;
        canvas.put(bx + 2, row, app.theme.glyph("cross"), Role::Error, Role::Panel, AttrBold);
        canvas.put(bx + 4, row++, CanvasUtil::fit_text(info.step_name, w - 8), Role::Foreground,
                   Role::Panel, AttrBold);
        row++;
        canvas.put(bx + 2, row++, "Last output", Role::Muted, Role::Panel);
        std::string detail = info.error_detail.empty() ? "This step printed no output." : info.error_detail;
        row += canvas.put_wrapped(bx + 2, row, w - 4, 5, detail, Role::Foreground, Role::Panel);
        row++;
        canvas.put(bx + 2, row++, CanvasUtil::fit_text("Log: " + info.log_path, w - 4),
                   Role::Muted, Role::Panel);
        if (!info.backup_path.empty() && row < by + h - 5)
            canvas.put(bx + 2, row++, CanvasUtil::fit_text("Backup: " + info.backup_path, w - 4),
                       Role::Muted, Role::Panel);
        int opt_y = by + h - 4;
        const int cell_w = 12;
        for (size_t i = 0; i < actions.size(); ++i) {
            bool active = static_cast<int>(i) == selected;
            int ax = bx + 2 + static_cast<int>(i) * cell_w;
            if (active)
                canvas.fill(ax, opt_y, cell_w - 1, 1, Role::OnAccent, Role::Container);
            std::string label = actions[i];
            if (active)
                label = app.theme.glyph("bar") + " " + label;
            canvas.put(ax + (active ? 0 : 1), opt_y, label,
                       active ? Role::OnAccent : Role::Foreground,
                       active ? Role::Container : Role::Panel, active ? AttrBold : AttrNone);
        }
        canvas.put(bx + 2, by + h - 2,
                   CanvasUtil::fit_text(descriptions[static_cast<size_t>(selected)], w - 4),
                   Role::Muted, Role::Panel);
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
        Layout layout = layout_for(app);
        draw_chrome(app, canvas, "PAUSED", "Enter resume   L log   Ctrl+C stop");
        int w = std::min(layout.w, 58);
        int h = 8;
        int bx = centered_x(canvas.width(), w);
        int by = layout.y + std::max(0, (layout.h - h) / 2);
        canvas.box(bx, by, w, h, "Paused", Role::Rule, Role::Panel, Role::Warn,
                   app.theme.unicode());
        canvas.put(bx + 2, by + 2, "The installer paused after this step failed:", Role::Muted,
                   Role::Panel);
        canvas.put(bx + 2, by + 3, CanvasUtil::fit_text(info.step_name, w - 4), Role::Error,
                   Role::Panel, AttrBold);
        canvas.put_wrapped(bx + 2, by + 5, w - 4, 2,
                           "Enter reopens the failure card. Nothing else runs until you choose.",
                           Role::Secondary, Role::Panel);
        blit(app, canvas);
        std::string key = normalize_key(app, Input::wait_key());
        if (key.empty())
            continue;
        if (key == "enter" || key == "f")
            return "resume";
        if (key == "l" || key == "L")
            run_log_view(app, info.log_path);
        else if (key == "ctrl_c" || key == "escape")
            return "stop";
    }
    return "stop";
}

std::string cancel_card(AppContext& app) {
    std::vector<std::string> options = {"Keep running", "Stop after this step", "Stop now"};
    std::vector<std::string> helps = {
        "Return to the run.",
        "Finish this step, save progress, then stop.",
        "Stop now and keep completed work and the log.",
    };
    int selected = 0;
    while (!g_quit) {
        refresh_size(app);
        if (!ensure_size(app))
            return "continue";
        Canvas canvas(app.caps.width, app.caps.height);
        Layout layout = layout_for(app);
        draw_chrome(app, canvas, "CANCEL", "Up/Down choose   Enter confirm   Esc keep running");
        int w = std::min(layout.w, 58);
        int h = 12;
        int bx = centered_x(canvas.width(), w);
        int by = layout.y + std::max(0, (layout.h - h) / 2);
        canvas.box(bx, by, w, h, "Stop installation?", Role::Rule, Role::Panel, Role::Warn,
                   app.theme.unicode());
        canvas.put_wrapped(bx + 2, by + 2, w - 4, 2,
                           "Completed steps stay in place and the installer keeps the log.",
                           Role::Muted, Role::Panel);
        for (size_t i = 0; i < options.size(); ++i) {
            bool active = static_cast<int>(i) == selected;
            draw_choice_row(app, canvas, bx + 1, by + 4 + static_cast<int>(i), w - 2, active,
                            options[i]);
        }
        canvas.put(bx + 2, by + h - 2,
                   CanvasUtil::fit_text(helps[static_cast<size_t>(selected)], w - 4),
                   Role::Secondary, Role::Panel);
        blit(app, canvas);
        std::string key = normalize_key(app, Input::wait_key());
        if (key.empty())
            continue;
        if (key == "KEY_left" || key == "KEY_up")
            selected = std::max(0, selected - 1);
        else if (key == "KEY_right" || key == "KEY_down")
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
        Canvas canvas(app.caps.width, app.caps.height);
        Layout layout = layout_for(app);
        int show = std::max(1, layout.h - 1);
        long max_top = std::max(0L, static_cast<long>(lines.size()) - show);
        if (follow)
            top = max_top;
        top = std::clamp(top, 0L, max_top);
        draw_chrome(app, canvas, "LOG",
                    std::string(follow ? "Following" : "Paused") +
                        "   Up/Down scroll   n/p issues   L/Esc close");
        canvas.draw_log(layout.x, layout.y, layout.w, show, lines, top, app.theme,
                        Role::Surface);
        if (max_top > 0)
            canvas.put(layout.x + layout.w - 11, layout.y + show,
                       std::to_string(top + 1) + "/" + std::to_string(max_top + 1), Role::Muted,
                       Role::Surface);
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
