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

std::string start_screen(AppContext& app) {
    struct ActionOption {
        std::string id;
        std::string title;
        std::string detail;
    };
    std::vector<ActionOption> actions;
    actions.push_back({"install", "Install Caelestia", "Install the shell, packages, themes and configs."});
    if (app.facts.installed) {
        actions.push_back({"update", "Update Caelestia", "Pull the latest code and rebuild the shell."});
        actions.push_back({"uninstall", "Uninstall Caelestia", "Remove Caelestia and restore backups where possible."});
    }
    actions.push_back({"exit", "Exit", "Leave without changing anything."});
    int selected = app.facts.installed ? 1 : 0;

    while (!g_quit) {
        refresh_size(app);
        if (!ensure_size(app))
            return "exit";
        Canvas canvas(app.caps.width, app.caps.height);
        Layout layout = layout_for(app);
        draw_chrome(app, canvas, "START", "Up/Down move   Enter select   Esc quit   ? help");

        const auto& art = (app.theme.unicode() && !app.theme.splash_art().empty())
                              ? app.theme.splash_art()
                              : app.theme.splash_art_ascii();
        int art_width = 0;
        for (const auto& line : art)
            art_width =
                std::max(art_width, static_cast<int>(CanvasUtil::display_width(line)));
        bool show_art = app.theme.rich() && !art.empty() && art_width <= layout.w;
        int gap = layout.tall ? 2 : 1;
        auto total_height = [&](bool with_art) {
            int rows = with_art ? static_cast<int>(art.size()) + 2 : 0;
            rows += 3;                 // title, subtitle, credits
            rows += gap + 1 + gap;     // prompt and spacing
            rows += static_cast<int>(actions.size());
            rows += gap + 1;           // description
            return rows;
        };
        if (show_art && total_height(true) > layout.h)
            show_art = false;

        int start_y = layout.y + std::max(0, (layout.h - total_height(show_art)) / 2);
        int y = start_y;
        if (show_art) {
            for (const auto& line : art)
                canvas.put_center(y++, line, Role::Accent, Role::Surface, AttrBold);
            y += gap;
        }
        canvas.put_center(y++, "Caelestia", Role::Primary, Role::Surface, AttrBold);
        canvas.put_center(y++, "A clean desktop shell for KDE Plasma", Role::Secondary, Role::Surface);
        std::string credits;
        if (!app.theme.splash_author().empty() && !app.theme.splash_co_author().empty())
            credits = "by " + app.theme.splash_author() + " & " + app.theme.splash_co_author();
        else
            credits = app.theme.splash_author() + app.theme.splash_co_author();
        canvas.put_center(y++, credits, Role::Muted, Role::Surface);
        y += gap;
        canvas.put_center(y++, "What would you like to do?", Role::Foreground, Role::Surface,
                          AttrBold);
        y += gap;

        int card_w = std::min(layout.w, layout.wide ? 60 : 52);
        int card_x = centered_x(canvas.width(), card_w);
        for (size_t i = 0; i < actions.size(); ++i) {
            bool active = static_cast<int>(i) == selected;
            draw_choice_row(app, canvas, card_x, y++, card_w, active, actions[i].title);
        }
        y += gap;
        canvas.put(card_x + 2, y,
                   CanvasUtil::fit_text(actions[static_cast<size_t>(selected)].detail, card_w - 4),
                   Role::Muted, Role::Surface);

        blit(app, canvas);
        std::string key = normalize_key(app, Input::wait_key());
        if (key.empty())
            continue;
        if (key == "KEY_up" || key == "k")
            selected = std::max(0, selected - 1);
        else if (key == "KEY_down" || key == "j")
            selected = std::min(static_cast<int>(actions.size()) - 1, selected + 1);
        else if (key.size() == 1 && key[0] >= '1' && key[0] <= '9') {
            int index = key[0] - '1';
            if (index < static_cast<int>(actions.size()))
                selected = index;
        } else if (key == "enter" || key == " ") {
            return actions[static_cast<size_t>(selected)].id;
        } else if (key == "escape" || key == "ctrl_c" || key == "signal_interrupt") {
            return "exit";
        }
    }
    return "exit";
}

bool preflight_screen(AppContext& app) {
    bool details = false;
    int scroll = 0;
    std::string notice;
    while (!g_quit) {
        refresh_size(app);
        if (!ensure_size(app))
            return false;
        Canvas canvas(app.caps.width, app.caps.height);
        Layout layout = layout_for(app);
        int col_w = std::min(layout.w, layout.wide ? 82 : 76);
        int col_x = centered_x(canvas.width(), col_w);
        bool has_blocker = app.facts.blocker_count() > 0;
        bool blocked = has_blocker && !app.opts.force;
        std::string footer;
        if (blocked)
            footer = details ? "Up/Down scroll   D hide details   Esc back"
                             : "Esc back " + ui_dash(app) + " resolve blockers (or use --force)";
        else
            footer = details ? "Up/Down scroll   D hide details   Enter continue   Esc back"
                             : "Enter continue   D details   Esc back";
        draw_chrome(app, canvas, "SYSTEM CHECK", footer);

        struct CheckRow {
            std::string label;
            std::string value;
            std::string glyph;
            Role role;
        };
        std::vector<CheckRow> rows;
        bool supported = app.facts.base_distro == "arch" || app.facts.base_distro == "fedora" ||
                         app.facts.base_distro == "debian";
        bool system_ok = supported && !app.facts.package_manager.empty();
        std::string system_value = app.facts.package_manager;
        if (!supported)
            system_value = "Unsupported distribution";
        else if (system_value.empty())
            system_value = "No supported package manager";
        rows.push_back({"System", system_value,
                        system_ok ? app.theme.glyph("check") : app.theme.glyph("cross"),
                        system_ok ? Role::Ok : Role::Error});

        bool access = app.facts.root || app.facts.sudo;
        rows.push_back({"Access",
                        app.facts.root ? "root" : app.facts.sudo ? "sudo available" : "sudo unavailable",
                        access ? app.theme.glyph("check") : app.theme.glyph("cross"),
                        access ? Role::Ok : Role::Error});

        std::string existing = "Not installed";
        std::string existing_glyph = app.theme.glyph("check");
        Role existing_role = Role::Ok;
        if (app.facts.installed) {
            existing = app.action == Model::Action::Uninstall ? "Installed " + ui_dash(app) + " will be removed"
                       : app.action == Model::Action::Update  ? "Installed " + ui_dash(app) + " will update"
                                                               : "Installed " + ui_dash(app) + " will be replaced";
            existing_glyph = app.theme.glyph("caution");
            existing_role = Role::Warn;
        }
        rows.push_back({"Existing", existing, existing_glyph, existing_role});

        Role disk_role = Role::Muted;
        std::string disk_glyph = app.theme.glyph("dot");
        std::string disk_value = "Unknown";
        if (app.facts.free_bytes > 0) {
            long long gib = app.facts.free_bytes / (1024LL * 1024LL * 1024LL);
            disk_value = std::to_string(gib) + " GiB free";
            if (app.facts.free_bytes < 2LL * 1024LL * 1024LL * 1024LL) {
                disk_role = Role::Error;
                disk_glyph = app.theme.glyph("cross");
                disk_value = "Only " + disk_value;
            } else if (app.facts.free_bytes < 5LL * 1024LL * 1024LL * 1024LL) {
                disk_role = Role::Warn;
                disk_glyph = app.theme.glyph("caution");
                disk_value = "Low: " + disk_value;
            } else {
                disk_role = Role::Ok;
                disk_glyph = app.theme.glyph("check");
            }
        }
        rows.push_back({"Disk", disk_value, disk_glyph, disk_role});

        rows.push_back({"Network", app.facts.network ? "Online" : "Offline " + ui_dash(app) + " downloads may fail",
                        app.facts.network ? app.theme.glyph("check") : app.theme.glyph("caution"),
                        app.facts.network ? Role::Ok : Role::Warn});

        std::vector<const Model::Finding*> extra;
        for (const auto& finding : app.facts.findings) {
            if (finding.level == Model::Finding::Level::Info)
                continue;
            bool covered = false;
            for (const char* title :
                 {"Unsupported distribution", "No supported package manager",
                  "Administrator access unavailable", "Not enough free disk space",
                  "Low disk space", "Network lookup failed", "Caelestia is already installed",
                  "Desktop session is running"}) {
                if (finding.title == title) {
                    covered = true;
                    break;
                }
            }
            if (!covered)
                extra.push_back(&finding);
        }

        int card_h = static_cast<int>(rows.size()) + 2;
        int block_h = 3 + card_h + 1;
        if (!details) {
            for (const Model::Finding* finding : extra)
                block_h += finding->level == Model::Finding::Level::Blocker ? 4 : 2;
        }
        int y = details ? layout.y : layout.y + std::max(0, (layout.h - block_h) / 2);
        canvas.put(col_x, y++, "This machine", Role::Primary, Role::Surface, AttrBold);
        std::string summary = app.facts.distro_pretty;
        if (!app.facts.arch.empty() && app.facts.arch != "unknown")
            summary += ui_dot(app) + app.facts.arch;
        if (!app.facts.package_manager.empty())
            summary += ui_dot(app) + app.facts.package_manager;
        canvas.put(col_x, y++, CanvasUtil::fit_text(summary, col_w), Role::Muted, Role::Surface);
        y++;

        canvas.box(col_x, y, col_w, card_h, "", Role::Rule, Role::Panel, Role::Primary,
                   app.theme.unicode());
        int ry = y + 1;
        for (const auto& row : rows) {
            canvas.put(col_x + 2, ry, row.glyph, row.role, Role::Panel, AttrBold);
            canvas.put(col_x + 4, ry, CanvasUtil::fit_text(row.label, 14), Role::Muted, Role::Panel);
            Role value_role = row.role == Role::Muted ? Role::Muted : row.role;
            canvas.put(col_x + 19, ry, CanvasUtil::fit_text(row.value, col_w - 21), value_role,
                       Role::Panel);
            ry++;
        }
        y += card_h + 1;

        int avail_rows = std::max(1, canvas.height() - y - 3);
        if (details) {
            std::vector<TextLine> lines;
            for (const auto& finding : app.facts.findings) {
                Role role = finding.level == Model::Finding::Level::Blocker ? Role::Error
                            : finding.level == Model::Finding::Level::Warn  ? Role::Warn
                                                                           : Role::Muted;
                std::string glyph = finding.level == Model::Finding::Level::Blocker
                                        ? app.theme.glyph("cross")
                                    : finding.level == Model::Finding::Level::Warn
                                        ? app.theme.glyph("caution")
                                        : app.theme.glyph("dot");
                append_wrapped(lines, glyph + " " + finding.title, role, col_w);
                if (!finding.detail.empty())
                    append_wrapped(lines, "   " + finding.detail, Role::Muted, col_w);
                if (!finding.fix.empty())
                    append_wrapped(lines, "   Fix: " + finding.fix, Role::Secondary, col_w);
            }
            if (!app.facts.findings.empty())
                lines.push_back({"", Role::Foreground});
            lines.push_back({"System details", Role::Primary, AttrBold});
            append_wrapped(lines, "  Base: " + app.facts.base_distro + "   Session: " +
                                      (app.facts.session_type.empty() ? "console" : app.facts.session_type),
                          Role::Muted, col_w);
            if (!app.facts.tools_missing.empty()) {
                std::string missing;
                for (size_t i = 0; i < app.facts.tools_missing.size(); ++i) {
                    if (i)
                        missing += ", ";
                    missing += app.facts.tools_missing[i];
                }
                append_wrapped(lines, "  Missing tools: " + missing, Role::Muted, col_w);
            }
            if (app.opts.force && has_blocker) {
                append_wrapped(lines, "  --force is set: prerequisite blockers will be bypassed.",
                               Role::Warn, col_w);
            }
            scroll = std::clamp(scroll, 0, max_scroll_for(lines, avail_rows));
            draw_lines(canvas, lines, col_x, y, col_w, avail_rows, scroll, Role::Surface);
            if (max_scroll_for(lines, avail_rows) > 0) {
                canvas.put(col_x + col_w - 10, canvas.height() - 3,
                           std::to_string(scroll + 1) + "/" +
                               std::to_string(max_scroll_for(lines, avail_rows) + 1),
                           Role::Muted, Role::Surface);
            }
        } else {
            int row = y;
            for (const Model::Finding* finding : extra) {
                if (row >= canvas.height() - 3)
                    break;
                Role role = finding->level == Model::Finding::Level::Blocker ? Role::Error : Role::Warn;
                std::string glyph = finding->level == Model::Finding::Level::Blocker
                                        ? app.theme.glyph("cross")
                                        : app.theme.glyph("caution");
                canvas.put(col_x, row, glyph, role, Role::Surface, AttrBold);
                canvas.put(col_x + 2, row++, CanvasUtil::fit_text(finding->title, col_w - 2), role,
                           Role::Surface);
                if (finding->level == Model::Finding::Level::Blocker) {
                    row += canvas.put_wrapped(col_x + 4, row, col_w - 4, 2, finding->detail,
                                              Role::Muted, Role::Surface);
                    if (!finding->fix.empty())
                        row += canvas.put_wrapped(col_x + 4, row, col_w - 4, 2,
                                                  "Fix: " + finding->fix, Role::Secondary,
                                                  Role::Surface);
                }
                row++;
            }
        }
        if (!notice.empty())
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
                scroll = std::max(0, scroll - avail_rows);
        } else if (key == "KEY_page_down") {
            if (details)
                scroll += avail_rows;
        } else if (key == "enter") {
            if (blocked) {
                notice = "Resolve blockers first, or relaunch with --force.";
                continue;
            }
            return true;
        } else if (key == "escape" || key == "ctrl_c" || key == "signal_interrupt") {
            return false;
        }
    }
    return false;
}

std::string preset_screen(AppContext& app) {
    struct Option {
        std::string id;
        std::string title;
        std::string subtitle;
        std::string detail;
    };
    std::vector<Option> options = {
        {"recommended", "Recommended", "Balanced defaults for most people",
         "Installs the shell, appearance, SDDM theme, and core packages."},
        {"minimal", "Minimal", "Core shell and config only",
         "Skips optional packages, theming extras, SDDM, and extra apps."},
        {"edit", "Custom", "Choose every option yourself",
         "Walk through each question and pick exactly what you want."},
    };
    int selected = 0;
    while (!g_quit) {
        refresh_size(app);
        if (!ensure_size(app))
            return "back";
        Canvas canvas(app.caps.width, app.caps.height);
        Layout layout = layout_for(app);
        draw_chrome(app, canvas, "SETUP", "Up/Down move   Enter select   Esc back");
        int col_w = std::min(layout.w, layout.wide ? 68 : 60);
        int col_x = centered_x(canvas.width(), col_w);
        int gap = layout.tall ? 2 : 1;
        int block_h = 2 + gap + static_cast<int>(options.size()) + gap + 2;
        int y = layout.y + std::max(0, (layout.h - block_h) / 2);
        canvas.put(col_x, y++, "Choose a setup preset", Role::Primary, Role::Surface, AttrBold);
        canvas.put(col_x, y++, "You can review the plan before anything runs.", Role::Muted,
                   Role::Surface);
        y += gap;
        for (size_t i = 0; i < options.size(); ++i) {
            bool active = static_cast<int>(i) == selected;
            draw_choice_row(app, canvas, col_x, y, col_w, active, options[i].title,
                            options[i].subtitle);
            y++;
        }
        y += gap;
        canvas.put_wrapped(col_x + 2, y, col_w - 4, 2,
                           options[static_cast<size_t>(selected)].detail, Role::Secondary,
                           Role::Surface);
        blit(app, canvas);
        std::string key = normalize_key(app, Input::wait_key());
        if (key.empty())
            continue;
        if (key == "KEY_up" || key == "k")
            selected = std::max(0, selected - 1);
        else if (key == "KEY_down" || key == "j")
            selected = std::min(static_cast<int>(options.size()) - 1, selected + 1);
        else if (key.size() == 1 && key[0] >= '1' && key[0] <= '9') {
            int idx = key[0] - '1';
            if (idx < static_cast<int>(options.size()))
                selected = idx;
        } else if (key == "enter" || key == " ") {
            return options[static_cast<size_t>(selected)].id;
        } else if (key == "escape" || key == "ctrl_c" || key == "signal_interrupt") {
            return "back";
        }
    }
    return "back";
}

namespace {
struct QuestionPage {
    std::string title;
    std::string help;
    std::vector<Model::Choice> choices;
};
std::vector<QuestionPage> build_question_pages(const Model::Menu& menu) {
    std::vector<QuestionPage> pages;
    std::vector<bool> used(menu.groups.size(), false);
    auto add_group = [&](const std::string& id, QuestionPage* target) {
        for (size_t i = 0; i < menu.groups.size(); ++i) {
            if (menu.groups[i].id != id || used[i])
                continue;
            used[i] = true;
            if (!target) {
                QuestionPage page;
                page.title = menu.groups[i].title;
                page.help = menu.groups[i].help;
                page.choices = menu.groups[i].choices;
                pages.push_back(std::move(page));
            } else {
                target->choices.insert(target->choices.end(), menu.groups[i].choices.begin(),
                                       menu.groups[i].choices.end());
                if (!menu.groups[i].help.empty()) {
                    if (!target->help.empty())
                        target->help += " ";
                    target->help += menu.groups[i].help;
                }
            }
        }
    };
    QuestionPage appearance;
    appearance.title = "Appearance & login";
    add_group("menu_appearance", &appearance);
    add_group("menu_shell", &appearance);
    if (!appearance.choices.empty())
        pages.push_back(std::move(appearance));
    add_group("menu_apps", nullptr);
    add_group("menu_packages", nullptr);
    add_group("menu_behavior", nullptr);
    for (size_t i = 0; i < menu.groups.size(); ++i) {
        if (!used[i]) {
            QuestionPage page;
            page.title = menu.groups[i].title;
            page.help = menu.groups[i].help;
            page.choices = menu.groups[i].choices;
            pages.push_back(std::move(page));
        }
    }
    return pages;
}

const std::vector<std::string> kOptionalApps = {
    "INSTALL_VSCODE", "INSTALL_ZED", "INSTALL_SPICETIFY",
    "INSTALL_DISCORD", "INSTALL_TODOIST", "INSTALL_FIREFOX_THEME",
};

bool bulk_apps_on(const std::map<std::string, std::string>& answers) {
    for (const auto& id : kOptionalApps)
        if (answers.count(id) && answers.at(id) == "true")
            return true;
    return false;
}

bool bulk_apps_all_on(const std::map<std::string, std::string>& answers) {
    for (const auto& id : kOptionalApps)
        if (!answers.count(id) || answers.at(id) != "true")
            return false;
    return true;
}
} // namespace

bool questions_screen(AppContext& app) {
    auto pages = build_question_pages(app.menu);
    if (pages.empty())
        return true;
    size_t page_index = 0;
    int selected = 0;
    // Rows are either a choice index or the bulk apps row (-1).
    while (!g_quit) {
        refresh_size(app);
        if (!ensure_size(app))
            return false;
        const QuestionPage& page = pages[page_index];
        std::vector<int> rows;
        if (page.choices.size() > 0 && page.choices[0].group_id == "menu_apps")
            rows.push_back(-1);
        for (size_t i = 0; i < page.choices.size(); ++i)
            if (Model::row_state(page.choices[i], app.answers.values).show)
                rows.push_back(static_cast<int>(i));
        selected = std::clamp(selected, 0, std::max(0, static_cast<int>(rows.size()) - 1));

        Canvas canvas(app.caps.width, app.caps.height);
        Layout layout = layout_for(app);
        draw_chrome(app, canvas, "OPTIONS", "Up/Down move   Space toggle   Enter next   Esc back");

        int col_w = std::min(layout.w, layout.wide ? 84 : 78);
        int col_x = centered_x(canvas.width(), col_w);
        int max_rows = std::max(3, layout.h - 8);
        int visible_rows = std::min(static_cast<int>(rows.size()), max_rows);
        int card_h = visible_rows + 2;
        int gap = layout.tall ? 2 : 1;
        int block_h = 3 + gap + card_h + gap;
        int y = layout.y + std::max(0, (layout.h - block_h) / 2);

        canvas.put(col_x + 1, y++, "Question " + std::to_string(page_index + 1) + " of " +
                                      std::to_string(pages.size()),
                   Role::Muted, Role::Surface);
        canvas.put(col_x + 1, y++, page.title, Role::Primary, Role::Surface, AttrBold);
        if (!page.help.empty())
            canvas.put_wrapped(col_x + 1, y, col_w - 2, 1, page.help, Role::Muted, Role::Surface);
        y += gap;

        int card_y = y;
        canvas.box(col_x, card_y, col_w, card_h, "", Role::Rule, Role::Panel, Role::Primary,
                   app.theme.unicode());
        int scroll = 0;
        if (selected >= visible_rows)
            scroll = selected - visible_rows + 1;
        for (int r = 0; r < visible_rows; ++r) {
            int row_index = scroll + r;
            int choice_index = rows[static_cast<size_t>(row_index)];
            bool active = row_index == selected;
            std::string title;
            std::string trailing;
            bool enabled = true;
            if (choice_index < 0) {
                bool any = bulk_apps_on(app.answers.values);
                bool all = bulk_apps_all_on(app.answers.values);
                std::string box = all ? app.theme.glyph("checkbox_on")
                                      : any ? "[~]"
                                            : app.theme.glyph("checkbox_off");
                title = box + "  Theme my apps";
            } else {
                const Model::Choice& choice = page.choices[static_cast<size_t>(choice_index)];
                Model::RowState state = Model::row_state(choice, app.answers.values);
                if (!state.show)
                    continue;
                std::string value = app.answers.get(choice.id);
                if (choice.type == "boolean") {
                    title = (value == "true" ? app.theme.glyph("checkbox_on")
                                             : app.theme.glyph("checkbox_off")) +
                            "  " + choice.title;
                } else if (choice.type == "select") {
                    title = choice.title + ":  " + app.theme.glyph("select_left") + " " + value +
                            " " + app.theme.glyph("select_right");
                } else {
                    title = choice.title + ":  " + value;
                }
                auto base = app.answers.baseline.find(choice.id);
                std::string baseline = base != app.answers.baseline.end() ? base->second : "";
                if (value != baseline)
                    trailing = "*";
                if (!state.enabled) {
                    title += "  (" + state.reason + ")";
                    enabled = false;
                }
            }
            draw_choice_row(app, canvas, col_x + 1, card_y + 1 + r, col_w - 2, active, title,
                            trailing, enabled);
        }
        y += card_h + gap;

        const Model::Choice* selected_choice = nullptr;
        if (selected < static_cast<int>(rows.size()) && rows[static_cast<size_t>(selected)] >= 0)
            selected_choice = &page.choices[static_cast<size_t>(rows[static_cast<size_t>(selected)])];
        std::string help;
        if (selected_choice) {
            auto state = Model::row_state(*selected_choice, app.answers.values);
            help = state.enabled
                       ? selected_choice->help
                       : "Unavailable: " + state.reason +
                             (selected_choice->help.empty() ? "" : " " + ui_dash(app) + " " + selected_choice->help);
        } else {
            help = "Turn theming on or off for every optional app at once.";
        }
        canvas.put_wrapped(col_x + 1, y, col_w - 2, 2, help, Role::Muted, Role::Surface);

        blit(app, canvas);
        std::string key = normalize_key(app, Input::wait_key());
        if (key.empty())
            continue;
        if (key == "KEY_up" || key == "k")
            selected = std::max(0, selected - 1);
        else if (key == "KEY_down" || key == "j")
            selected = std::min(std::max(0, static_cast<int>(rows.size()) - 1), selected + 1);
        else if (key == "KEY_page_up")
            selected = std::max(0, selected - visible_rows);
        else if (key == "KEY_page_down")
            selected = std::min(std::max(0, static_cast<int>(rows.size()) - 1),
                                selected + visible_rows);
        else if (key.size() == 1 && key[0] >= '1' && key[0] <= '9') {
            int idx = key[0] - '1';
            if (idx < static_cast<int>(rows.size()))
                selected = idx;
        } else if (key == " ") {
            if (selected >= static_cast<int>(rows.size()))
                continue;
            int choice_index = rows[static_cast<size_t>(selected)];
            if (choice_index < 0) {
                bool any = bulk_apps_on(app.answers.values);
                for (const auto& id : kOptionalApps) {
                    if (app.answers.values.count(id))
                        app.answers.values[id] = any ? "false" : "true";
                }
            } else {
                const Model::Choice& choice = page.choices[static_cast<size_t>(choice_index)];
                Model::RowState state = Model::row_state(choice, app.answers.values);
                if (!state.enabled)
                    continue;
                if (choice.type == "boolean") {
                    app.answers.values[choice.id] =
                        app.answers.get(choice.id) == "true" ? "false" : "true";
                } else if (choice.type == "select" && !choice.options.empty()) {
                    int idx = 0;
                    auto it = std::find(choice.options.begin(), choice.options.end(),
                                        app.answers.get(choice.id));
                    if (it != choice.options.end())
                        idx = static_cast<int>(it - choice.options.begin());
                    idx = (idx + 1) % static_cast<int>(choice.options.size());
                    app.answers.values[choice.id] = choice.options[static_cast<size_t>(idx)];
                }
            }
            Model::normalize_answers(app.menu, app.answers.values);
        } else if (key == "KEY_left" || key == "KEY_right") {
            if (selected < static_cast<int>(rows.size()) && rows[static_cast<size_t>(selected)] >= 0) {
                int choice_index = rows[static_cast<size_t>(selected)];
                const Model::Choice& choice = page.choices[static_cast<size_t>(choice_index)];
                Model::RowState state = Model::row_state(choice, app.answers.values);
                if (state.enabled && choice.type == "select" && !choice.options.empty()) {
                    int idx = 0;
                    auto it = std::find(choice.options.begin(), choice.options.end(),
                                        app.answers.get(choice.id));
                    if (it != choice.options.end())
                        idx = static_cast<int>(it - choice.options.begin());
                    int delta = key == "KEY_right" ? 1 : -1;
                    idx = (idx + delta + static_cast<int>(choice.options.size())) %
                          static_cast<int>(choice.options.size());
                    app.answers.values[choice.id] = choice.options[static_cast<size_t>(idx)];
                    Model::normalize_answers(app.menu, app.answers.values);
                }
            }
        } else if (key == "enter" || key == "tab") {
            if (page_index + 1 < pages.size()) {
                ++page_index;
                selected = 0;
            } else {
                Model::normalize_answers(app.menu, app.answers.values);
                app.answers.preset = Model::detect_preset(app.menu, app.answers.values);
                return true;
            }
        } else if (key == "KEY_shift_tab" || key == "escape" || key == "ctrl_c") {
            if (page_index > 0) {
                --page_index;
                selected = 0;
            } else {
                return false;
            }
        }
    }
    return false;
}
} // namespace UI
