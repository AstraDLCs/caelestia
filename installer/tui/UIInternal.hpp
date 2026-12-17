#pragma once

#include "Canvas.hpp"
#include "UI.hpp"

#include <csignal>
#include <string>
#include <vector>

extern volatile sig_atomic_t g_sigint_received;
extern volatile sig_atomic_t g_sigterm_received;

namespace UI::Detail {
constexpr int kMinWidth = 80;
constexpr int kMinHeight = 24;

struct TextLine {
    std::string text;
    Role role = Role::Foreground;
    int attr = AttrNone;
};

std::string read_file_range(const std::string& path);
void append_wrapped(std::vector<TextLine>& lines, const std::string& text, Role role, int width,
                    int attr = AttrNone);
void draw_lines(Canvas& canvas, const std::vector<TextLine>& lines, int x, int y, int w, int h,
                int scroll);
void configure_theme(AppContext& app);
void blit(AppContext& app, const Canvas& canvas);
void draw_chrome(AppContext& app, Canvas& canvas, const std::string& screen,
                 const std::string& footer);
std::string normalize_key(AppContext& app, const std::string& key);
void draw_too_small(AppContext& app);
int max_scroll_for(const std::vector<TextLine>& lines, int height);
std::string safe_str(const char* value);
std::string status_label(const std::string& status);
Role status_role(const std::string& status);
} // namespace UI::Detail
