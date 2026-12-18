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

namespace UI::Detail {
std::string read_file_range(const std::string& path) {
    std::ifstream file(path, std::ios::binary);
    if (!file)
        return "";
    file.seekg(0, std::ios::end);
    std::streamoff length = file.tellg();
    const std::streamoff kMax = 1024 * 1024;
    if (length > kMax)
        file.seekg(length - kMax, std::ios::beg);
    else
        file.seekg(0, std::ios::beg);
    std::ostringstream out;
    out << file.rdbuf();
    return out.str();
}

std::string safe_str(const char* value) {
    return value ? value : "";
}

void append_wrapped(std::vector<TextLine>& lines, const std::string& text, Role role, int width,
                    int attr) {
    for (const auto& piece : CanvasUtil::wrap_text(text, width)) {
        TextLine line;
        line.text = piece;
        line.role = role;
        line.attr = attr;
        lines.push_back(std::move(line));
    }
}

void draw_lines(Canvas& canvas, const std::vector<TextLine>& lines, int x, int y, int w, int h,
                int scroll, Role bg) {
    int shown = 0;
    for (int i = scroll; i < static_cast<int>(lines.size()) && shown < h; ++i, ++shown) {
        const auto& line = lines[static_cast<size_t>(i)];
        canvas.put(x, y + shown, CanvasUtil::fit_text(line.text, w), line.role, bg, line.attr);
    }
}

Layout layout_for(const AppContext& app) {
    Layout layout;
    int screen_w = std::max(1, app.caps.width);
    int screen_h = std::max(1, app.caps.height);
    int margin = screen_w >= 160 ? 12 : screen_w >= 120 ? 6 : 3;
    int max_w = screen_w >= 150 ? 94 : 84;
    layout.w = std::clamp(screen_w - margin * 2, 60, max_w);
    if (layout.w > screen_w)
        layout.w = screen_w;
    layout.x = (screen_w - layout.w) / 2;
    layout.compact = screen_w < 100 || screen_h < 30;
    layout.wide = screen_w >= 140 && screen_h >= 36;
    layout.tall = screen_h >= 34;
    layout.y = 3;
    layout.h = std::max(1, screen_h - layout.y - 2);
    return layout;
}

int centered_x(int screen_width, int content_width) {
    return std::max(0, (screen_width - content_width) / 2);
}

std::string ui_dot(const AppContext& app) {
    return app.theme.unicode() ? "  ·  " : "  -  ";
}

std::string ui_dash(const AppContext& app) {
    return app.theme.unicode() ? "·" : "-";
}

void draw_rule(Canvas& canvas, int x, int y, int w, bool unicode, Role role) {
    if (w <= 0)
        return;
    std::string line;
    const std::string glyph = unicode ? "─" : "-";
    for (int i = 0; i < w; ++i)
        line += glyph;
    canvas.put(x, y, line, role, Role::Surface);
}

void draw_choice_row(AppContext& app, Canvas& canvas, int x, int y, int w, bool selected,
                     const std::string& label, const std::string& trailing, bool enabled) {
    Role bg = selected ? Role::Container : Role::Surface;
    if (selected)
        canvas.fill(x, y, w, 1, Role::OnAccent, bg);
    std::string lead = selected ? app.theme.glyph("bar") : " ";
    canvas.put(x, y, lead, selected ? Role::Accent : Role::Muted, bg,
               selected ? AttrBold : AttrNone);
    int trailing_w =
        trailing.empty() ? 0 : static_cast<int>(CanvasUtil::display_width(trailing)) + 2;
    Role fg = !enabled ? Role::Muted : (selected ? Role::OnAccent : Role::Foreground);
    canvas.put(x + 2, y, CanvasUtil::fit_text(label, std::max(1, w - 4 - trailing_w)), fg, bg,
               selected ? AttrBold : AttrNone);
    if (!trailing.empty()) {
        int tx = x + std::max(2, w - trailing_w + 1);
        canvas.put(tx, y, trailing, selected ? Role::OnAccent : Role::Muted, bg,
                   selected ? AttrBold : AttrNone);
    }
}

void configure_theme(AppContext& app) {
    app.theme.configure(app.caps, app.opts.no_color, app.opts.glyph_pref, app.opts.style_pref);
}

void blit(AppContext& app, const Canvas& canvas) {
    std::cout << "\x1b[?2026h" << canvas.render(app.theme) << "\x1b[?2026l" << std::flush;
}

void draw_chrome(AppContext& app, Canvas& canvas, const std::string& screen,
                 const std::string& footer) {
    int h = canvas.height();
    canvas.clear(Role::Surface);
    Layout layout = layout_for(app);
    canvas.put(layout.x, 0, "CAELESTIA", Role::Primary, Role::Surface, AttrBold);
    int tx = layout.x + 9;
    if (!screen.empty()) {
        std::string label = ui_dot(app) + screen;
        canvas.put(tx, 0, label, Role::Muted, Role::Surface);
        tx += static_cast<int>(CanvasUtil::display_width(label)) + 2;
    }
    if (app.opts.demo) {
        canvas.put(tx, 0, " DEMO ", Role::Warn, Role::Container, AttrBold);
    }
    std::string machine = app.facts.distro_pretty;
    if (!machine.empty()) {
        int width = static_cast<int>(CanvasUtil::display_width(machine));
        int mx = layout.x + layout.w - width;
        if (mx > tx)
            canvas.put(mx, 0, machine, Role::Muted, Role::Surface);
    }
    draw_rule(canvas, layout.x, 1, layout.w, app.theme.unicode(), Role::Rule);
    if (h >= 4 && !footer.empty())
        canvas.put(layout.x, h - 1, CanvasUtil::fit_text(footer, layout.w), Role::Muted,
                   Role::Surface);
}

std::string normalize_key(AppContext& app, const std::string& key) {
    if (key.empty()) {
        if (g_resized.exchange(false)) {
            UI::refresh_size(app);
        }
        return "";
    }
    if (key == "ctrl_z") {
        Term::suspend();
        UI::refresh_size(app);
        return "";
    }
    if (key == "ctrl_l" || key == "F3") {
        UI::refresh_size(app);
        return "";
    }
    if (key == "ctrl_t" || key == "F4") {
        app.opts.style_pref = app.theme.rich() ? 1 : 2;
        configure_theme(app);
        return "";
    }
    if (key == "?" || key == "F1") {
        UI::help_overlay(app);
        return "";
    }
    return key;
}

void draw_too_small(AppContext& app) {
    Canvas canvas(app.caps.width, app.caps.height);
    canvas.clear(Role::Surface);
    int mid = std::max(1, canvas.height() / 2);
    canvas.put_center(mid - 2, "CAELESTIA", Role::Primary, Role::Surface, AttrBold);
    canvas.put_center(mid - 1, app.theme.glyph("caution") + "  Terminal too small", Role::Warn,
                      Role::Surface, AttrBold);
    std::string times = app.theme.unicode() ? "×" : "x";
    canvas.put_center(mid, "Need at least 80 " + times + " 24 (you have " +
                               std::to_string(app.caps.width) + " " + times + " " +
                               std::to_string(app.caps.height) + ")",
                      Role::Foreground, Role::Surface);
    canvas.put_center(mid + 1, "Resize the window, or press Esc to quit", Role::Muted,
                      Role::Surface);
    blit(app, canvas);
}

int max_scroll_for(const std::vector<TextLine>& lines, int height) {
    return std::max(0, static_cast<int>(lines.size()) - height);
}


std::string status_label(const std::string& status) {
    if (status == "RUNNING")
        return "running";
    if (status == "OK")
        return "done";
    if (status == "WARN")
        return "warn";
    if (status == "FAILED")
        return "failed";
    if (status == "SKIPPED")
        return "skipped";
    if (status == "IGNORED")
        return "ignored";
    return "pending";
}

Role status_role(const std::string& status) {
    if (status == "RUNNING")
        return Role::Primary;
    if (status == "OK")
        return Role::Ok;
    if (status == "WARN")
        return Role::Warn;
    if (status == "FAILED")
        return Role::Error;
    if (status == "SKIPPED")
        return Role::Skipped;
    if (status == "IGNORED")
        return Role::Ignored;
    return Role::Muted;
}

} // namespace UI::Detail

namespace UI {
using namespace Detail;

void refresh_size(AppContext& app) {
    Term::get_size();
    app.caps.width = g_term_width;
    app.caps.height = g_term_height;
}

bool ensure_size(AppContext& app) {
    refresh_size(app);
    while (app.caps.width < kMinWidth || app.caps.height < kMinHeight) {
        if (g_quit)
            return false;
        draw_too_small(app);
        std::string key = Input::wait_key(120);
        if (key == "escape" || key == "ctrl_c" || key == "signal_interrupt")
            return false;
        refresh_size(app);
        configure_theme(app);
    }
    configure_theme(app);
    return true;
}

std::vector<std::string> read_log_tail(const std::string& path, size_t max_lines) {
    std::string content = read_file_range(path);
    std::vector<std::string> lines;
    std::string line;
    for (char c : content) {
        if (c == '\n') {
            lines.push_back(Term::strip_ansi(line));
            line.clear();
        } else {
            line += c;
        }
    }
    if (!line.empty())
        lines.push_back(Term::strip_ansi(line));
    if (lines.size() > max_lines)
        lines.erase(lines.begin(), lines.end() - static_cast<long>(max_lines));
    return lines;
}

void help_overlay(AppContext& app) {
    if (!app.caps.tty)
        return;
    while (!g_quit) {
        if (app.caps.width < kMinWidth || app.caps.height < kMinHeight) {
            ensure_size(app);
            refresh_size(app);
        }
        Canvas canvas(app.caps.width, app.caps.height);
        draw_chrome(app, canvas, "HELP", "Esc / Enter close");
        int box_w = std::min(layout_for(app).w, 76);
        int box_h = std::min(canvas.height() - 6, 24);
        int bx = centered_x(canvas.width(), box_w);
        int by = (canvas.height() - box_h) / 2;
        canvas.box(bx, by, box_w, box_h, "Keys", Role::Rule, Role::Panel, Role::Primary,
                   app.theme.unicode());
        std::vector<TextLine> lines;
        auto add = [&](const std::string& key, const std::string& text, Role role = Role::Foreground) {
            lines.push_back({CanvasUtil::fit_text(key, 16) + "  " + text, role});
        };
        add("Up/Down j/k", "Move through lists");
        add("Enter / Space", "Select, toggle, or continue");
        add("Left/Right", "Change the selected option");
        add("Tab / Shift+Tab", "Next or previous question");
        add("D", "Show or hide details on review and system check");
        add("Esc", "Back or close an overlay");
        add("1-9", "Jump to an item in a list");
        add("? / F1", "Show this help");
        add("L", "View the full log during or after a run");
        add("Ctrl+L / F3", "Redraw the screen");
        add("Ctrl+T / F4", "Toggle rich and basic rendering");
        add("Ctrl+Z", "Suspend the installer");
        add("Ctrl+C", "Cancel a run and choose when to stop");
        add("", "");
        add("Modes", "--plain is linear text; --ascii/--no-color force basic mode.", Role::Muted);
        add("Credits", app.theme.splash_author() + ui_dot(app) + app.theme.splash_co_author(),
            Role::Secondary);
        int row_y = by + 2;
        for (size_t i = 0; i < lines.size() && row_y < by + box_h - 2; ++i, ++row_y)
            canvas.put(bx + 2, row_y, CanvasUtil::fit_text(lines[i].text, box_w - 4), lines[i].role,
                       Role::Panel);
        blit(app, canvas);
        std::string key = Input::wait_key();
        if (key == "escape" || key == "enter" || key == "?" || key == "F1" ||
            key == "signal_interrupt")
            return;
    }
}

void error_screen(AppContext& app, const std::string& title, const std::string& message,
                  const std::string& fix) {
    if (!app.caps.tty)
        return;
    while (!g_quit) {
        refresh_size(app);
        Canvas canvas(std::max(app.caps.width, kMinWidth), std::max(app.caps.height, kMinHeight));
        draw_chrome(app, canvas, "PROBLEM", "Enter / Esc close");
        int w = std::min(layout_for(app).w, 76);
        int h = 12;
        int x = centered_x(canvas.width(), w);
        int y = (canvas.height() - h) / 2;
        canvas.box(x, y, w, h, "Problem", Role::Rule, Role::Panel, Role::Error,
                   app.theme.unicode());
        int row = y + 2;
        row += canvas.put_wrapped(x + 2, row, w - 4, 2, title, Role::Error, Role::Panel, AttrBold);
        row++;
        row += canvas.put_wrapped(x + 2, row, w - 4, 4, message, Role::Foreground, Role::Panel);
        if (!fix.empty()) {
            row++;
            row += canvas.put_wrapped(x + 2, row, w - 4, 3, fix, Role::Warn, Role::Panel);
        }
        blit(app, canvas);
        std::string key = Input::wait_key();
        if (key == "enter" || key == "escape" || key == "signal_interrupt")
            return;
    }
}


bool confirm_typed(AppContext& app, const std::string& title, const std::string& prompt,
                   const std::string& expected) {
    std::string value;
    while (!g_quit) {
        refresh_size(app);
        if (!ensure_size(app))
            return false;
        Canvas canvas(app.caps.width, app.caps.height);
        draw_chrome(app, canvas, title, "Enter confirm   Esc cancel");
        int w = std::min(layout_for(app).w, 64), h = 10;
        int bx = centered_x(canvas.width(), w);
        int by = (canvas.height() - h) / 2;
        canvas.box(bx, by, w, h, "Confirm", Role::Rule, Role::Panel, Role::Warn,
                   app.theme.unicode());
        canvas.put_wrapped(bx + 2, by + 2, w - 4, 2, prompt, Role::Foreground, Role::Panel);
        canvas.put(bx + 2, by + 5, "> ", Role::Primary, Role::Panel, AttrBold);
        canvas.put(bx + 4, by + 5, CanvasUtil::fit_text(value, w - 8) + "_", Role::Primary,
                   Role::Panel);
        blit(app, canvas);
        std::string key = Input::wait_key();
        if (key.empty()) {
            if (g_resized.exchange(false))
                refresh_size(app);
            continue;
        }
        if (key == "escape" || key == "ctrl_c")
            return false;
        if (key == "backspace" || key == "delete") {
            Input::pop_last_utf8(value);
            continue;
        }
        if (key == "enter") {
            if (Model::trim_copy(value) == expected)
                return true;
            value.clear();
            continue;
        }
        if (key.rfind("paste:", 0) == 0) {
            for (char c : key.substr(6))
                if (static_cast<unsigned char>(c) >= 32 &&
                    static_cast<unsigned char>(c) != 127)
                    value += c;
        } else if (Input::is_text_input(key)) {
            value += key;
        }
    }
    return false;
}

} // namespace UI
