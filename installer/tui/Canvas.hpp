#pragma once

#include "Theme.hpp"

#include <string>
#include <vector>

namespace CanvasUtil {
size_t display_width(const std::string& text);
std::string fit_text(const std::string& text, int max_width);
std::vector<std::string> wrap_text(const std::string& text, int width);
std::string utf8_substr(const std::string& text, int start_col, int max_width);
} // namespace CanvasUtil

struct Cell {
    std::string glyph = " ";
    Role fg = Role::Foreground;
    Role bg = Role::Surface;
    int attr = AttrNone;
    bool continuation = false;
};

class Canvas {
  public:
    Canvas(int width, int height);

    int width() const { return width_; }
    int height() const { return height_; }

    void clear(Role bg = Role::Surface);
    void put(int x, int y, const std::string& text, Role fg = Role::Foreground,
             Role bg = Role::Surface, int attr = AttrNone, int max_width = -1);
    void put_center(int y, const std::string& text, Role fg = Role::Foreground,
                    Role bg = Role::Surface, int attr = AttrNone);
    void fill(int x, int y, int w, int h, Role fg, Role bg, const std::string& glyph = " ");
    void box(int x, int y, int w, int h, const std::string& title = "",
             Role border = Role::Rule, Role bg = Role::Panel,
             Role title_color = Role::Primary, bool unicode = false);
    int put_wrapped(int x, int y, int w, int max_h, const std::string& text,
                    Role fg = Role::Foreground, Role bg = Role::Surface,
                    int attr = AttrNone);
    void draw_log(int x, int y, int w, int h, const std::vector<std::string>& lines,
                  long top, const Theme& theme, Role bg = Role::Panel);
    std::string render(const Theme& theme) const;

  private:
    int width_;
    int height_;
    std::vector<Cell> cells_;

    Cell* at(int x, int y);
    const Cell* at(int x, int y) const;
};
