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
    std::vector<std::pair<std::string, std::pair<std::string, std::string>>> actions;
    actions.push_back({"install", {"Install Caelestia", "Install the shell, packages, themes, and configs."}});
    if (app.facts.installed) {
        actions.push_back({"update", {"Update Caelestia", "Pull the latest code and rebuild the shell."}});
        actions.push_back({"uninstall", {"Uninstall Caelestia", "Remove the shell and restore backups where available."}});
    }
    actions.push_back({"exit", {"Exit", "Leave without changing anything."}});
    int selected = app.facts.installed ? 1 : 0;
    while (!g_quit) {
        refresh_size(app);
        if (!ensure_size(app))
            return "exit";
        Canvas canvas(app.caps.width, app.caps.height);
        draw_chrome(app, canvas, "START", "Up/Down move   Enter select   Esc exit");
        int content_x = 4;
        int row = 3;
        const auto& art = app.theme.splash_art();
        if (app.theme.rich() && !art.empty()) {
            int art_width = 0;
            for (const auto& line : art)
                art_width = std::max(art_width, static_cast<int>(CanvasUtil::display_width(line)));
            if (art_width <= canvas.width() - 12 && static_cast<int>(art.size()) + 10 <= canvas.height()) {
                for (const auto& line : art) {
                    canvas.put_center(row++, line, Role::Accent, Role::Surface, AttrBold);
                }
                row++;
                canvas.put_center(row++, "Caelestia installer", Role::Primary, Role::Surface, AttrBold);
                canvas.put_center(row++, app.theme.splash_author(), Role::Muted, Role::Surface);
                row++;
            }
        }
        if (row < 5)
            row = 5;
        canvas.put(content_x, row++, "What would you like to do?", Role::Primary, Role::Surface, AttrBold);
        row++;
        for (size_t i = 0; i < actions.size(); ++i) {
            bool active = static_cast<int>(i) == selected;
            std::string line = (active ? app.theme.glyph("arrow") : " ") + " " +
                               actions[i].second.first;
            canvas.put(content_x + 1, row++, line, active ? Role::Primary : Role::Muted,
                       Role::Surface, active ? AttrBold : AttrNone);
        }
        row++;
        if (selected >= 0 && selected < static_cast<int>(actions.size())) {
            canvas.put_wrapped(content_x + 1, row, canvas.width() - content_x - 6, 2,
                               actions[static_cast<size_t>(selected)].second.second,
                               Role::Secondary, Role::Surface);
        }
        if (!app.facts.findings.empty()) {
            int warn_row = canvas.height() - 7;
            if (warn_row > row + 2) {
                int shown = 0;
                for (const auto& finding : app.facts.findings) {
                    if (shown >= 2 || warn_row >= canvas.height() - 3)
                        break;
                    Role role = finding.level == Model::Finding::Level::Blocker
                                    ? Role::Error
                                    : finding.level == Model::Finding::Level::Warn ? Role::Warn
                                                                                   : Role::Muted;
                    std::string prefix = finding.level == Model::Finding::Level::Blocker
                                             ? app.theme.glyph("cross")
                                             : finding.level == Model::Finding::Level::Warn
                                                   ? app.theme.glyph("warn")
                                                   : app.theme.glyph("square");
                    canvas.put(content_x, warn_row++, " " + prefix + " " + finding.title, role,
                               Role::Surface);
                    ++shown;
                }
            }
        }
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
            return actions[static_cast<size_t>(selected)].first;
        } else if (key == "escape" || key == "ctrl_c" || key == "signal_interrupt") {
            return "exit";
        }
    }
    return "exit";
}

bool preflight_screen(AppContext& app) {
    int scroll = 0;
    while (!g_quit) {
        refresh_size(app);
        if (!ensure_size(app))
            return false;
        Canvas canvas(app.caps.width, app.caps.height);
        std::vector<TextLine> lines;
        int wrap_w = canvas.width() - 8;
        lines.push_back({"This machine", Role::Primary, AttrBold});
        lines.push_back({"  Distribution: " + app.facts.distro_pretty + " (" + app.facts.base_distro + ")" +
                             "  arch: " + app.facts.arch,
                         Role::Foreground});
        lines.push_back({"  Package manager: " +
                             (app.facts.package_manager.empty() ? "none found" : app.facts.package_manager) +
                             "   session: " +
                             (app.facts.session_type.empty() ? "console" : app.facts.session_type),
                         Role::Foreground});
        lines.push_back({std::string("  Administrator access: ") +
                             (app.facts.root ? "root" : app.facts.sudo ? "sudo available" : "unavailable"),
                         Role::Foreground});
        lines.push_back({"  Existing Caelestia install: " +
                             std::string(app.facts.installed ? "yes" : "no"),
                         Role::Foreground});
        lines.push_back({"  Free disk space: " +
                             (app.facts.free_bytes > 0
                                  ? std::to_string(app.facts.free_bytes / (1024 * 1024 * 1024)) +
                                        " GiB"
                                  : "unknown"),
                         Role::Foreground});
        lines.push_back({"  Network lookup: " + std::string(app.facts.network ? "ok" : "failed"),
                         Role::Foreground});
        lines.push_back({"", Role::Foreground});
        bool has_blocker = app.facts.blocker_count() > 0;
        lines.push_back({"Checks", Role::Primary, AttrBold});
        for (const auto& finding : app.facts.findings) {
            Role role = finding.level == Model::Finding::Level::Blocker
                            ? Role::Error
                            : finding.level == Model::Finding::Level::Warn ? Role::Warn
                                                                           : Role::Muted;
            std::string glyph = finding.level == Model::Finding::Level::Blocker
                                    ? app.theme.glyph("cross")
                                    : finding.level == Model::Finding::Level::Warn
                                          ? app.theme.glyph("warn")
                                          : app.theme.glyph("square");
            append_wrapped(lines, "  " + glyph + " " + finding.title, role, wrap_w);
            if (!finding.detail.empty())
                append_wrapped(lines, "      " + finding.detail, Role::Muted, wrap_w);
            if (!finding.fix.empty())
                append_wrapped(lines, "      Fix: " + finding.fix, Role::Secondary, wrap_w);
        }
        if (has_blocker && app.opts.force) {
            lines.push_back({"", Role::Warn});
            lines.push_back({"  --force is set: blockers will be overridden.", Role::Warn});
        }
        int content_h = canvas.height() - 6;
        scroll = std::clamp(scroll, 0, max_scroll_for(lines, content_h));
        draw_chrome(app, canvas, "THIS MACHINE",
                    has_blocker && !app.opts.force
                        ? "Esc back — fix blockers before continuing"
                        : "Up/Down scroll   Enter continue   Esc back");
        draw_lines(canvas, lines, 3, 2, canvas.width() - 6, content_h, scroll);
        if (max_scroll_for(lines, content_h) > 0) {
            canvas.put(canvas.width() - 6, canvas.height() - 3,
                       std::to_string(scroll + 1) + "/" +
                           std::to_string(max_scroll_for(lines, content_h) + 1),
                       Role::Muted, Role::Container);
        }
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
        else if (key == "enter") {
            if (has_blocker && !app.opts.force) {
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
        std::string help;
    };
    std::vector<Option> options = {
        {"recommended", "Recommended", "Defaults for most users: all core packages, appearance, and no extra apps."},
        {"minimal", "Minimal", "Core shell and configuration only; optional packages, theming extras, SDDM, and apps are off."},
        {"edit", "Custom / edit answers", "Choose every question yourself."},
        {"back", "Back", "Return to the action choice."},
    };
    int selected = 0;
    while (!g_quit) {
        refresh_size(app);
        if (!ensure_size(app))
            return "back";
        Canvas canvas(app.caps.width, app.caps.height);
        draw_chrome(app, canvas, "SETUP", "Up/Down move   Enter select   Esc back");
        int x = 4;
        int row = 3;
        canvas.put(x, row++, "Choose a setup preset", Role::Primary, Role::Surface, AttrBold);
        canvas.put(x, row++, "Presets cover every question. You can edit a preset afterwards.", Role::Muted,
                   Role::Surface);
        row += 1;
        for (size_t i = 0; i < options.size(); ++i) {
            bool active = static_cast<int>(i) == selected;
            std::string line = (active ? app.theme.glyph("arrow") : " ") + " " + options[i].title;
            canvas.put(x + 1, row++, line, active ? Role::Primary : Role::Foreground, Role::Surface,
                       active ? AttrBold : AttrNone);
        }
        row += 1;
        canvas.put_wrapped(x + 1, row, canvas.width() - x - 6, 3,
                           options[static_cast<size_t>(selected)].help, Role::Secondary,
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
        draw_chrome(app, canvas, "OPTIONS · " + page.title,
                    "Up/Down move  Space toggle  Left/Right change  Enter next  Esc back");
        int x = 4;
        int y = 2;
        canvas.put(x, y++, "question " + std::to_string(page_index + 1) + "/" +
                               std::to_string(pages.size()),
                   Role::Muted, Role::Surface);
        if (!page.help.empty())
            canvas.put_wrapped(x, y++, canvas.width() - x - 4, 1, page.help, Role::Secondary,
                               Role::Surface);
        y++;
        int list_y = y;
        int max_rows = canvas.height() - list_y - 6;
        int scroll = 0;
        if (static_cast<int>(rows.size()) > max_rows && selected >= max_rows)
            scroll = selected - max_rows + 1;
        for (int r = 0; r < max_rows && scroll + r < static_cast<int>(rows.size()); ++r) {
            int row_index = scroll + r;
            int choice_index = rows[static_cast<size_t>(row_index)];
            bool active = row_index == selected;
            std::string marker = active ? app.theme.glyph("arrow") + " " : "  ";
            std::string title;
            std::string suffix;
            Role role = active ? Role::Primary : Role::Foreground;
            int attr = active ? AttrBold : AttrNone;
            if (choice_index < 0) {
                bool any = bulk_apps_on(app.answers.values);
                bool all = bulk_apps_all_on(app.answers.values);
                std::string box = all ? app.theme.glyph("checkbox_on")
                                      : any ? (app.theme.unicode() ? "[~]" : "[~]")
                                            : app.theme.glyph("checkbox_off");
                title = box + " Theme my apps (all optional apps)";
                suffix = "  [bulk]";
            } else {
                const Model::Choice& choice = page.choices[static_cast<size_t>(choice_index)];
                Model::RowState state = Model::row_state(choice, app.answers.values);
                if (!state.show)
                    continue;
                std::string display = choice.title;
                std::string value = app.answers.get(choice.id);
                if (choice.type == "boolean") {
                    display = (value == "true" ? app.theme.glyph("checkbox_on")
                                               : app.theme.glyph("checkbox_off")) +
                              " " + display;
                } else if (choice.type == "select") {
                    display = choice.title + ": " + app.theme.glyph("select_left") + " " + value +
                              " " + app.theme.glyph("select_right");
                } else {
                    display = choice.title + ": " + value;
                }
                auto base = app.answers.baseline.find(choice.id);
                std::string baseline = base != app.answers.baseline.end() ? base->second : "";
                if (value != baseline)
                    suffix = " *";
                if (!state.enabled) {
                    display += "  (" + state.reason + ")";
                    role = Role::Muted;
                    attr = AttrNone;
                }
                title = display;
            }
            std::string prefix = marker + CanvasUtil::fit_text(title, canvas.width() - x - 10);
            canvas.put(x, list_y + r, prefix, role, Role::Surface, attr);
            if (!suffix.empty())
                canvas.put(x + std::min(canvas.width() - x - 8,
                                        static_cast<int>(CanvasUtil::display_width(prefix))),
                           list_y + r, suffix, Role::Warn, Role::Surface);
        }
        int help_y = canvas.height() - 6;
        const Model::Choice* selected_choice = nullptr;
        if (selected < static_cast<int>(rows.size()) && rows[static_cast<size_t>(selected)] >= 0)
            selected_choice = &page.choices[static_cast<size_t>(rows[static_cast<size_t>(selected)])];
        if (selected_choice) {
            auto state = Model::row_state(*selected_choice, app.answers.values);
            std::string help = state.enabled ? selected_choice->help
                                             : "Unavailable: " + state.reason +
                                                   (selected_choice->help.empty() ? "" : " — " + selected_choice->help);
            canvas.put_wrapped(x, help_y, canvas.width() - x - 4, 3, help, Role::Secondary,
                               Role::Surface);
        } else {
            canvas.put_wrapped(x, help_y, canvas.width() - x - 4, 3,
                               "Turns theming on or off for every optional app at once.",
                               Role::Secondary, Role::Surface);
        }
        blit(app, canvas);
        std::string key = normalize_key(app, Input::wait_key());
        if (key.empty())
            continue;
        if (key == "KEY_up" || key == "k")
            selected = std::max(0, selected - 1);
        else if (key == "KEY_down" || key == "j")
            selected = std::min(std::max(0, static_cast<int>(rows.size()) - 1), selected + 1);
        else if (key == "KEY_page_up")
            selected = std::max(0, selected - 7);
        else if (key == "KEY_page_down")
            selected = std::min(std::max(0, static_cast<int>(rows.size()) - 1), selected + 7);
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
