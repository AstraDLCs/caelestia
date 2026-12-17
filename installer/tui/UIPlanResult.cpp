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

bool plan_screen(AppContext& app, const Model::Plan& plan) {
    int scroll = 0;
    while (!g_quit) {
        refresh_size(app);
        if (!ensure_size(app))
            return false;
        Canvas canvas(app.caps.width, app.caps.height);
        int wrap_w = canvas.width() - 8;
        std::vector<TextLine> lines;
        std::string heading = plan.action == Model::Action::Install
                                  ? "Review before install"
                                  : plan.action == Model::Action::Update ? "Review before update"
                                                                         : "Review before uninstall";
        lines.push_back({heading, Role::Primary, AttrBold});
        if (app.opts.demo) {
            lines.push_back({"DEMO MODE — nothing will be installed, updated, or removed.", Role::Warn,
                             AttrBold});
            lines.push_back({"", Role::Foreground});
        }
        for (const auto& line : plan.lines)
            append_wrapped(lines, line, Role::Foreground, wrap_w);
        if (!plan.blockers.empty()) {
            lines.push_back({"", Role::Foreground});
            lines.push_back({"Blockers", Role::Error, AttrBold});
            for (const auto& finding : plan.blockers) {
                append_wrapped(lines, "  " + app.theme.glyph("cross") + " " + finding.title, Role::Error,
                               wrap_w);
                append_wrapped(lines, "    " + finding.detail, Role::Muted, wrap_w);
                if (!finding.fix.empty())
                    append_wrapped(lines, "    Fix: " + finding.fix, Role::Secondary, wrap_w);
            }
        }
        if (!plan.warnings.empty()) {
            lines.push_back({"", Role::Foreground});
            lines.push_back({"Warnings", Role::Warn, AttrBold});
            for (const auto& finding : plan.warnings) {
                append_wrapped(lines, "  " + app.theme.glyph("warn") + " " + finding.title, Role::Warn,
                               wrap_w);
                append_wrapped(lines, "    " + finding.detail, Role::Muted, wrap_w);
            }
        }
        if (plan.action == Model::Action::Install) {
            lines.push_back({"", Role::Foreground});
            lines.push_back({"Steps", Role::Primary, AttrBold});
            for (const auto& item : plan.items) {
                Role role = item.included ? Role::Foreground : Role::Muted;
                std::string glyph = item.included ? app.theme.glyph("checkbox_on")
                                                  : app.theme.glyph("checkbox_off");
                std::string line = "  " + glyph + " " + item.step.name;
                if (!item.included)
                    line += "  (skipped: " + item.reason + ")";
                append_wrapped(lines, line, role, wrap_w);
            }
        }
        if (plan.destructive) {
            lines.push_back({"", Role::Warn});
            append_wrapped(lines,
                           plan.action == Model::Action::Uninstall
                               ? "This removes Caelestia files, configs, and the lockscreen plugin."
                               : "An existing Caelestia installation will be overwritten/updated.",
                           Role::Warn, wrap_w);
        }
        bool blocked = !plan.blockers.empty() && !app.opts.force;
        int content_h = canvas.height() - 6;
        scroll = std::clamp(scroll, 0, max_scroll_for(lines, content_h));
        std::string footer = blocked ? "Esc back — resolve blockers (or use --force)"
                                     : "Up/Down scroll   Enter confirm   Esc back";
        draw_chrome(app, canvas, "PLAN", footer);
        draw_lines(canvas, lines, 3, 2, canvas.width() - 6, content_h, scroll);
        if (max_scroll_for(lines, content_h) > 0)
            canvas.put(canvas.width() - 6, canvas.height() - 3,
                       std::to_string(scroll + 1) + "/" +
                           std::to_string(max_scroll_for(lines, content_h) + 1),
                       Role::Muted, Role::Container);
        blit(app, canvas);
        std::string key = normalize_key(app, Input::wait_key());
        if (key.empty())
            continue;
        if (key == "KEY_up" || key == "k")
            scroll = std::max(0, scroll - 1);
        else if (key == "KEY_down" || key == "j")
            scroll = std::min(max_scroll_for(lines, content_h), scroll + 1);
        else if (key == "KEY_page_up")
            scroll = std::max(0, scroll - content_h);
        else if (key == "KEY_page_down")
            scroll = std::min(max_scroll_for(lines, content_h), scroll + content_h);
        else if (key == "KEY_home")
            scroll = 0;
        else if (key == "KEY_end")
            scroll = max_scroll_for(lines, content_h);
        else if (key == "escape" || key == "ctrl_c" || key == "signal_interrupt")
            return false;
        else if (key == "enter") {
            if (blocked)
                continue;
            if (plan.destructive) {
                std::string expected = plan.action == Model::Action::Uninstall ? "uninstall"
                                                                               : "overwrite";
                std::string prompt =
                    plan.action == Model::Action::Uninstall
                        ? "Type 'uninstall' to confirm removing Caelestia."
                        : "Type 'overwrite' to confirm replacing the existing installation.";
                if (!UI::confirm_typed(app, "CONFIRM", prompt, expected))
                    continue;
            }
            return true;
        }
    }
    return false;
}

bool result_screen(AppContext& app, const Model::RunResult& result) {
    bool logout = false;
    std::string diag_path;
    while (!g_quit) {
        refresh_size(app);
        if (!ensure_size(app))
            break;
        Canvas canvas(app.caps.width, app.caps.height);
        bool has_problem = result.exit_code != 0 || result.failed_count > 0 || result.cancelled;
        bool has_notes = result.warn_count > 0 || result.ignored_count > 0 || result.skipped_count > 0;
        std::string action_title = app.action == Model::Action::Update      ? "UPDATE"
                                   : app.action == Model::Action::Uninstall ? "UNINSTALL"
                                                                             : "INSTALLATION";
        std::string title = has_problem ? action_title + " STOPPED"
                                        : has_notes ? action_title + " COMPLETE (NOTES)"
                                                    : action_title + " COMPLETE";
        Role title_role = has_problem ? Role::Error : has_notes ? Role::Warn : Role::Ok;
        draw_chrome(app, canvas, "RESULT",
                    app.opts.demo ? "L full log   D diagnostics   Enter exit"
                                  : "L full log   D diagnostics   O log out   Enter exit");
        int x = 4, y = 3;
        int w = canvas.width() - 8;
        canvas.put(x, y++, title, title_role, Role::Surface, AttrBold);
        y++;
        canvas.put(x, y++, "Elapsed: " + Model::format_duration(result.elapsed_ms / 1000.0) +
                               "   OK: " + std::to_string(result.ok_count) +
                               "   warnings: " + std::to_string(result.warn_count) +
                               "   skipped: " + std::to_string(result.skipped_count) +
                               "   ignored: " + std::to_string(result.ignored_count) +
                               "   failed: " + std::to_string(result.failed_count),
                   Role::Foreground, Role::Surface);
        canvas.put(x, y++, CanvasUtil::fit_text("Log: " + result.log_path, w), Role::Muted,
                   Role::Surface);
        if (!result.backup_dir.empty())
            canvas.put(x, y++, CanvasUtil::fit_text("Backup: " + result.backup_dir, w),
                       Role::Muted, Role::Surface);
        if (!diag_path.empty())
            canvas.put(x, y++, CanvasUtil::fit_text("Diagnostics: " + diag_path, w),
                       Role::Secondary, Role::Surface);
        y++;
        if (!result.failure_summary.empty()) {
            y += canvas.put_wrapped(x, y, w, 3, result.failure_summary, Role::Error,
                                    Role::Surface);
            y++;
        }
        auto list_section = [&](const std::string& label, const std::vector<std::string>& items,
                                Role role) {
            if (items.empty())
                return;
            canvas.put(x, y++, label, role, Role::Surface, AttrBold);
            for (const auto& item : items) {
                if (y >= canvas.height() - 5)
                    break;
                canvas.put(x + 2, y++, CanvasUtil::fit_text("- " + item, w - 2), role,
                           Role::Surface);
            }
            y++;
        };
        list_section("Failed steps", result.failed_steps, Role::Error);
        list_section("Ignored steps", result.ignored_steps, Role::Ignored);
        list_section("Skipped steps", result.skipped_steps, Role::Skipped);
        if (y < canvas.height() - 5) {
            std::string next_step =
                app.opts.demo ? "Demo mode: nothing on this system was changed."
                : app.action == Model::Action::Uninstall
                    ? "Removed Caelestia files; backups remain where the uninstaller left them."
                    : "Log out and back in to activate your new session.";
            canvas.put(x, y++, "Next steps", Role::Primary, Role::Surface, AttrBold);
            canvas.put(x + 2, y++, CanvasUtil::fit_text(next_step, w - 2), Role::Foreground,
                       Role::Surface);
            if (has_problem)
                canvas.put_wrapped(x + 2, y, w - 2, 2,
                                   "Open the full log or diagnostics before retrying.",
                                   Role::Secondary, Role::Surface);
        }
        blit(app, canvas);
        std::string key = normalize_key(app, Input::wait_key());
        if (key.empty())
            continue;
        if (key == "l" || key == "L") {
            run_log_view(app, result.log_path);
        } else if (key == "d" || key == "D") {
            Model::StorePaths paths = Model::store_paths();
            diag_path = paths.cache_dir + "/diagnostics-" + result.run_id + ".txt";
            std::ofstream out(diag_path);
            if (out) {
                out << "Caelestia installer diagnostics\n";
                out << "version=" << read_version(app.opts.bundle_dir) << "\n";
                out << "action=" << Model::action_name(app.action) << "\n";
                out << "run_id=" << result.run_id << "\n";
                out << "exit_code=" << result.exit_code << "\n";
                out << "log=" << result.log_path << "\n";
                out << "distro=" << app.facts.distro_pretty << " (" << app.facts.base_distro
                    << ")\n";
                out << "arch=" << app.facts.arch << "\n";
                out << "session=" << app.facts.session_type << "\n";
                out << "terminal=" << safe_str(std::getenv("TERM")) << " width=" << app.caps.width
                    << " height=" << app.caps.height << " depth=" << app.caps.depth << "\n";
                out << "failed=" << result.failed_count << " ignored=" << result.ignored_count
                    << " skipped=" << result.skipped_count << "\n";
            }
        } else if ((key == "o" || key == "O") && !app.opts.demo) {
            logout = true;
            return logout;
        } else if (key == "enter" || key == "escape" || key == "q" || key == "ctrl_c") {
            return logout;
        }
    }
    return logout;
}

int resume_screen(AppContext& app, const Model::Progress& progress) {
    std::vector<std::string> options = {"Resume", "Start over", "View log", "Back"};
    int selected = 0;
    int done = 0;
    for (const auto& [id, step] : progress.steps)
        if (step.status == "OK" || step.status == "WARN" || step.status == "SKIPPED" ||
            step.status == "IGNORED")
            ++done;
    while (!g_quit) {
        refresh_size(app);
        if (!ensure_size(app))
            return 2;
        Canvas canvas(app.caps.width, app.caps.height);
        draw_chrome(app, canvas, "RESUME", "Up/Down move   Enter select   Esc back");
        int x = 4, y = 3;
        int w = canvas.width() - 8;
        canvas.put(x, y++, "An unfinished installation was found", Role::Primary, Role::Surface,
                   AttrBold);
        canvas.put(x, y++, "Run: " + progress.run_id, Role::Foreground, Role::Surface);
        canvas.put(x, y++, "Completed: " + std::to_string(done) + "/" +
                               std::to_string(progress.steps.size()) + " steps",
                   Role::Foreground, Role::Surface);
        if (!progress.log_path.empty())
            canvas.put(x, y++, CanvasUtil::fit_text("Log: " + progress.log_path, w), Role::Muted,
                       Role::Surface);
        y += 2;
        for (size_t i = 0; i < options.size(); ++i) {
            bool active = static_cast<int>(i) == selected;
            canvas.put(x + 1, y++, (active ? app.theme.glyph("arrow") : " ") + " " + options[i],
                       active ? Role::Primary : Role::Foreground, Role::Surface,
                       active ? AttrBold : AttrNone);
        }
        blit(app, canvas);
        std::string key = normalize_key(app, Input::wait_key());
        if (key.empty())
            continue;
        if (key == "KEY_up" || key == "k")
            selected = std::max(0, selected - 1);
        else if (key == "KEY_down" || key == "j")
            selected = std::min(3, selected + 1);
        else if (key.size() == 1 && key[0] >= '1' && key[0] <= '4')
            selected = key[0] - '1';
        else if (key == "escape" || key == "ctrl_c" || key == "signal_interrupt")
            return 2;
        else if (key == "enter" || key == " ") {
            if (selected == 0)
                return 0;
            if (selected == 1)
                return 1;
            if (selected == 2) {
                run_log_view(app, progress.log_path);
            } else {
                return 2;
            }
        }
    }
    return 2;
}
} // namespace UI
