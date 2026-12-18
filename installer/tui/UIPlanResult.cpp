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
    bool details = false;
    int scroll = 0;
    std::string notice;
    while (!g_quit) {
        refresh_size(app);
        if (!ensure_size(app))
            return false;
        Canvas canvas(app.caps.width, app.caps.height);
        Layout layout = layout_for(app);
        int col_w = std::min(layout.w, layout.wide ? 86 : 80);
        int col_x = centered_x(canvas.width(), col_w);
        bool blocked = !plan.blockers.empty() && !app.opts.force;
        std::string footer;
        if (blocked)
            footer = details ? "Up/Down scroll   D hide details   Esc back"
                             : "Esc back " + ui_dash(app) + " fix blockers or relaunch with --force";
        else
            footer = details ? "Up/Down scroll   D hide details   Enter confirm   Esc back"
                             : "Enter confirm   D details   Esc back";
        draw_chrome(app, canvas, "REVIEW", footer);

        int approx_h = 4 + (plan.action == Model::Action::Install ? 5 : 3) + 2 + 2;
        if (app.opts.demo)
            approx_h++;
        if (plan.destructive)
            approx_h++;
        approx_h += 3 * static_cast<int>(plan.blockers.size());
        approx_h += static_cast<int>(plan.warnings.size());
        int y = details ? layout.y : layout.y + std::max(0, (layout.h - approx_h) / 2);
        std::string heading = plan.action == Model::Action::Install
                                  ? "Review before install"
                                  : plan.action == Model::Action::Update ? "Review before update"
                                                                         : "Review before uninstall";
        canvas.put(col_x, y++, heading, Role::Primary, Role::Surface, AttrBold);
        if (app.opts.demo)
            canvas.put(col_x, y++, "DEMO MODE " + ui_dash(app) + " this run changes nothing.",
                       Role::Warn, Role::Surface);
        std::string meta = plan.action == Model::Action::Install
                               ? std::to_string(plan.run_count) + " steps" +
                                     (plan.skip_count > 0 ? ui_dot(app) + std::to_string(plan.skip_count) +
                                                                " skipped"
                                                          : "")
                               : "1 step";
        if (!plan.changed_answers.empty()) {
            size_t changes = plan.changed_answers.size();
            meta += ui_dot(app) + std::to_string(changes) + (changes == 1 ? " change" : " changes");
        }
        if (plan.requires_logout)
            meta += ui_dot(app) + "log out after";
        canvas.put(col_x, y++, CanvasUtil::fit_text(meta, col_w), Role::Muted, Role::Surface);
        y++;

        if (details) {
            std::vector<TextLine> lines;
            lines.push_back({"Summary", Role::Primary, AttrBold});
            for (const auto& line : plan.lines)
                append_wrapped(lines, line, Role::Foreground, col_w);
            if (!plan.blockers.empty()) {
                lines.push_back({"", Role::Foreground});
                lines.push_back({"Blockers", Role::Error, AttrBold});
                for (const auto& finding : plan.blockers) {
                    append_wrapped(lines, app.theme.glyph("cross") + " " + finding.title,
                                   Role::Error, col_w);
                    append_wrapped(lines, "   " + finding.detail, Role::Muted, col_w);
                    if (!finding.fix.empty())
                        append_wrapped(lines, "   Fix: " + finding.fix, Role::Secondary, col_w);
                }
            }
            if (!plan.warnings.empty()) {
                lines.push_back({"", Role::Foreground});
                lines.push_back({"Warnings", Role::Warn, AttrBold});
                for (const auto& finding : plan.warnings) {
                    append_wrapped(lines, app.theme.glyph("caution") + " " + finding.title,
                                   Role::Warn, col_w);
                    append_wrapped(lines, "   " + finding.detail, Role::Muted, col_w);
                    if (!finding.fix.empty())
                        append_wrapped(lines, "   Fix: " + finding.fix, Role::Secondary, col_w);
                }
            }
            if (plan.action == Model::Action::Install) {
                lines.push_back({"", Role::Foreground});
                lines.push_back({"Steps", Role::Primary, AttrBold});
                for (const auto& item : plan.items) {
                    std::string glyph = item.included ? app.theme.glyph("checkbox_on")
                                                      : app.theme.glyph("checkbox_off");
                    std::string line = glyph + "  " + item.step.name;
                    if (!item.included)
                        line += "  (skipped: " + item.reason + ")";
                    append_wrapped(lines, line, item.included ? Role::Foreground : Role::Muted,
                                   col_w);
                }
            }
            int avail_rows = std::max(1, canvas.height() - y - 3);
            scroll = std::clamp(scroll, 0, max_scroll_for(lines, avail_rows));
            draw_lines(canvas, lines, col_x, y, col_w, avail_rows, scroll, Role::Surface);
            if (max_scroll_for(lines, avail_rows) > 0)
                canvas.put(col_x + col_w - 10, canvas.height() - 3,
                           std::to_string(scroll + 1) + "/" +
                               std::to_string(max_scroll_for(lines, avail_rows) + 1),
                           Role::Muted, Role::Surface);
        } else {
            struct SummaryRow {
                std::string label;
                std::string value;
                Role role;
            };
            bool backup = false;
            for (const auto& item : plan.items)
                if (item.included && item.step.id == "backup")
                    backup = true;
            std::vector<SummaryRow> summary;
            std::string action_label = plan.action == Model::Action::Install ? "Install"
                                       : plan.action == Model::Action::Update ? "Update"
                                                                              : "Uninstall";
            summary.push_back({"Action", action_label, Role::Foreground});
            if (plan.action == Model::Action::Install)
                summary.push_back({"Steps", std::to_string(plan.run_count) + " to run" +
                                                (plan.skip_count > 0
                                                     ? ", " + std::to_string(plan.skip_count) +
                                                           " skipped"
                                                     : ""),
                                   Role::Foreground});
            summary.push_back({"Changes", plan.changed_answers.empty()
                                              ? "Matches defaults"
                                              : std::to_string(plan.changed_answers.size()) +
                                                    (plan.changed_answers.size() == 1 ? " change"
                                                                                      : " changes"),
                               plan.changed_answers.empty() ? Role::Muted : Role::Foreground});
            if (plan.action == Model::Action::Install)
                summary.push_back({"Backup", backup ? "Save KDE config first" : "Skipped",
                                   backup ? Role::Foreground : Role::Warn});
            summary.push_back({"After", plan.requires_logout ? "Log out and back in"
                                                             : "No log out needed",
                               plan.requires_logout ? Role::Foreground : Role::Muted});

            int card_h = static_cast<int>(summary.size()) + 2;
            canvas.box(col_x, y, col_w, card_h, "", Role::Rule, Role::Panel, Role::Primary,
                       app.theme.unicode());
            int ry = y + 1;
            for (const auto& row : summary) {
                canvas.put(col_x + 2, ry, CanvasUtil::fit_text(row.label, 12), Role::Muted,
                           Role::Panel);
                canvas.put(col_x + 15, ry, CanvasUtil::fit_text(row.value, col_w - 17), row.role,
                           Role::Panel);
                ry++;
            }
            y += card_h + 1;

            if (plan.destructive) {
                std::string warning =
                    plan.action == Model::Action::Uninstall
                        ? app.theme.glyph("caution") +
                              "  Removes Caelestia files, configs, and the lockscreen plugin."
                        : app.theme.glyph("caution") +
                              "  This install overwrites the existing Caelestia setup.";
                canvas.put(col_x, y++, CanvasUtil::fit_text(warning, col_w), Role::Warn,
                           Role::Surface);
            }
            for (const auto& finding : plan.blockers) {
                if (y >= canvas.height() - 4)
                    break;
                canvas.put(col_x, y++, app.theme.glyph("cross") + "  " + finding.title, Role::Error,
                           Role::Surface, AttrBold);
                y += canvas.put_wrapped(col_x + 3, y, col_w - 3, 2, finding.detail, Role::Muted,
                                        Role::Surface);
                if (!finding.fix.empty())
                    y += canvas.put_wrapped(col_x + 3, y, col_w - 3, 2, "Fix: " + finding.fix,
                                            Role::Secondary, Role::Surface);
            }
            for (const auto& finding : plan.warnings) {
                if (y >= canvas.height() - 4)
                    break;
                if (plan.destructive && plan.action == Model::Action::Install &&
                    finding.title == "Caelestia is already installed")
                    continue;
                canvas.put(col_x, y++, app.theme.glyph("caution") + "  " + finding.title, Role::Warn,
                           Role::Surface);
            }
            if (!notice.empty())
                canvas.put(col_x, canvas.height() - 3, CanvasUtil::fit_text(notice, col_w),
                           Role::Warn, Role::Surface);
            else if (y < canvas.height() - 4)
                canvas.put(col_x, canvas.height() - 3, "Press D for answers and all steps.",
                           Role::Muted, Role::Surface);
        }
        if (details && !notice.empty())
            canvas.put(col_x, canvas.height() - 3, CanvasUtil::fit_text(notice, col_w), Role::Warn,
                       Role::Surface);

        blit(app, canvas);
        std::string key = normalize_key(app, Input::wait_key());
        if (key.empty())
            continue;
        if (key == "d" || key == "D") {
            details = !details;
            scroll = 0;
        } else if (key == "KEY_up" || key == "k") {
            if (details)
                scroll = std::max(0, scroll - 1);
        } else if (key == "KEY_down" || key == "j") {
            if (details)
                scroll += 1;
        } else if (key == "KEY_page_up") {
            if (details)
                scroll = std::max(0, scroll - 10);
        } else if (key == "KEY_page_down") {
            if (details)
                scroll += 10;
        } else if (key == "KEY_home") {
            scroll = 0;
        } else if (key == "KEY_end") {
            scroll = 1000000;
        } else if (key == "escape" || key == "ctrl_c" || key == "signal_interrupt") {
            return false;
        } else if (key == "enter") {
            if (blocked) {
                notice = "Fix the blockers first, or relaunch with --force.";
                continue;
            }
            if (plan.destructive) {
                std::string expected = plan.action == Model::Action::Uninstall ? "uninstall"
                                                                               : "overwrite";
                std::string prompt =
                    plan.action == Model::Action::Uninstall
                        ? "Type 'uninstall' to confirm removing Caelestia."
                        : "Type 'overwrite' to replace the existing installation.";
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
        Layout layout = layout_for(app);
        int col_w = std::min(layout.w, layout.wide ? 84 : 78);
        int col_x = centered_x(canvas.width(), col_w);
        bool partial = result.exit_code == Model::ExitCode::Partial;
        bool has_problem =
            (!partial && result.exit_code != 0) || result.failed_count > 0 || result.cancelled;
        bool has_notes = partial || result.warn_count > 0 || result.ignored_count > 0;
        std::string noun = app.action == Model::Action::Update      ? "Update"
                           : app.action == Model::Action::Uninstall ? "Uninstall"
                                                                    : "Installation";
        std::string title = has_problem ? noun + " stopped"
                            : has_notes ? noun + " complete with notes"
                                        : noun + " complete";
        Role title_role = has_problem ? Role::Error : has_notes ? Role::Warn : Role::Ok;
        std::string glyph = has_problem ? app.theme.glyph("cross")
                            : has_notes ? app.theme.glyph("caution")
                                        : app.theme.glyph("check");
        std::string footer = app.opts.demo ? "L log   D diagnostics   Enter exit"
                                           : "L log   D diagnostics   O log out   Enter exit";
        draw_chrome(app, canvas, "RESULT", footer);

        struct SummaryRow {
            std::string label;
            std::string value;
            Role role;
        };
        std::vector<SummaryRow> summary;
        summary.push_back({"Elapsed", Model::format_duration(result.elapsed_ms / 1000.0),
                           Role::Foreground});
        std::string counts = std::to_string(result.ok_count) + " done";
        if (result.warn_count > 0)
            counts += ui_dot(app) + std::to_string(result.warn_count) + " warned";
        if (result.skipped_count > 0)
            counts += ui_dot(app) + std::to_string(result.skipped_count) + " skipped";
        if (result.ignored_count > 0)
            counts += ui_dot(app) + std::to_string(result.ignored_count) + " ignored";
        if (result.failed_count > 0)
            counts += ui_dot(app) + std::to_string(result.failed_count) + " failed";
        summary.push_back(
            {"Steps", counts, has_problem ? Role::Error : has_notes ? Role::Warn : Role::Foreground});
        summary.push_back({"Log", result.log_path, Role::Muted});
        if (!result.backup_dir.empty())
            summary.push_back({"Backup", result.backup_dir, Role::Muted});
        if (!diag_path.empty())
            summary.push_back({"Diagnostics", diag_path, Role::Muted});

        bool show_notes = has_problem || has_notes;
        int card_h = static_cast<int>(summary.size()) + 2;
        int block_h = 3 + card_h + 1;
        if (!result.failure_summary.empty())
            block_h += 3;
        if (show_notes) {
            for (const auto* items : {&result.failed_steps, &result.ignored_steps, &result.skipped_steps})
                if (!items->empty())
                    block_h += 2 + std::min<int>(4, static_cast<int>(items->size())) +
                               (items->size() > 4 ? 1 : 0);
        }
        block_h += 2;
        int y = layout.y + std::max(0, (layout.h - block_h) / 2);
        canvas.put(col_x, y, glyph, title_role, Role::Surface, AttrBold);
        canvas.put(col_x + static_cast<int>(CanvasUtil::display_width(glyph)) + 1, y++, title, title_role, Role::Surface, AttrBold);
        y++;

        canvas.box(col_x, y, col_w, card_h, "", Role::Rule, Role::Panel, Role::Primary,
                   app.theme.unicode());
        int ry = y + 1;
        for (const auto& row : summary) {
            canvas.put(col_x + 2, ry, CanvasUtil::fit_text(row.label, 13), Role::Muted,
                       Role::Panel);
            canvas.put(col_x + 16, ry, CanvasUtil::fit_text(row.value, col_w - 18), row.role,
                       Role::Panel);
            ry++;
        }
        y += card_h + 1;

        if (!result.failure_summary.empty()) {
            y += canvas.put_wrapped(col_x, y, col_w, 2, result.failure_summary, Role::Error,
                                    Role::Surface);
            y++;
        }

        auto list_section = [&](const std::string& label, const std::vector<std::string>& items,
                                Role role) {
            if (items.empty() || y >= canvas.height() - 4)
                return;
            canvas.put(col_x, y++, label, role, Role::Surface, AttrBold);
            int shown = 0;
            for (const auto& item : items) {
                if (shown >= 4 || y >= canvas.height() - 4)
                    break;
                canvas.put(col_x + 2, y++, CanvasUtil::fit_text("- " + item, col_w - 2), role,
                           Role::Surface);
                ++shown;
            }
            if (items.size() > static_cast<size_t>(shown))
                canvas.put(col_x + 2, y++, "+ " + std::to_string(items.size() - shown) + " more",
                           Role::Muted, Role::Surface);
            y++;
        };
        if (show_notes) {
            list_section("Failed steps", result.failed_steps, Role::Error);
            list_section("Ignored steps", result.ignored_steps, Role::Ignored);
            list_section("Skipped steps", result.skipped_steps, Role::Skipped);
        }
        y++;
        std::string next_step;
        if (app.opts.demo)
            next_step = "Demo mode: this run changed nothing.";
        else if (app.action == Model::Action::Uninstall)
            next_step = "The uninstaller removed Caelestia files and left backups in place.";
        else
            next_step = "Log out and back in to activate your new session.";
        canvas.put(col_x, y++, CanvasUtil::fit_text(next_step, col_w), Role::Secondary,
                   Role::Surface);
        if (has_problem)
            canvas.put(col_x, y, "Open the log or diagnostics before retrying.", Role::Muted,
                       Role::Surface);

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
                out << "demo=" << (app.opts.demo ? "true" : "false") << "\n";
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
        Layout layout = layout_for(app);
        draw_chrome(app, canvas, "RESUME", "Up/Down move   Enter select   Esc back");
        int col_w = std::min(layout.w, layout.wide ? 68 : 60);
        int col_x = centered_x(canvas.width(), col_w);
        int gap = layout.tall ? 2 : 1;
        int block_h = 2 + 1 + static_cast<int>(options.size()) + gap;
        int y = layout.y + std::max(0, (layout.h - block_h) / 2);
        canvas.put(col_x, y++, "Unfinished installation", Role::Primary, Role::Surface, AttrBold);
        canvas.put(col_x, y++, "Run " + progress.run_id + ui_dot(app) + std::to_string(done) + "/" +
                                   std::to_string(progress.steps.size()) + " steps done",
                   Role::Muted, Role::Surface);
        if (!progress.log_path.empty())
            canvas.put(col_x, y++, CanvasUtil::fit_text("Log: " + progress.log_path, col_w),
                       Role::Muted, Role::Surface);
        y += gap;
        for (size_t i = 0; i < options.size(); ++i) {
            bool active = static_cast<int>(i) == selected;
            draw_choice_row(app, canvas, col_x, y++, col_w, active, options[i]);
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
            if (selected == 2)
                run_log_view(app, progress.log_path);
            else
                return 2;
        }
    }
    return 2;
}

} // namespace UI
