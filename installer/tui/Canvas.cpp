#include "Canvas.hpp"
#include "Term.hpp"

#include <algorithm>
#include <clocale>
#include <cwchar>
#include <sstream>

namespace {
uint32_t decode_utf8(const std::string& text, size_t pos, size_t& length) {
    unsigned char lead = static_cast<unsigned char>(text[pos]);
    if (lead < 0x80) {
        length = 1;
        return lead;
    }
    auto continuation = [&](size_t i) -> bool {
        return i < text.size() && (static_cast<unsigned char>(text[i]) & 0xC0) == 0x80;
    };
    if ((lead & 0xE0) == 0xC0 && continuation(pos + 1)) {
        length = 2;
        return ((lead & 0x1F) << 6) | (static_cast<unsigned char>(text[pos + 1]) & 0x3F);
    }
    if ((lead & 0xF0) == 0xE0 && continuation(pos + 1) && continuation(pos + 2)) {
        length = 3;
        return ((lead & 0x0F) << 12) |
               ((static_cast<unsigned char>(text[pos + 1]) & 0x3F) << 6) |
               (static_cast<unsigned char>(text[pos + 2]) & 0x3F);
    }
    if ((lead & 0xF8) == 0xF0 && continuation(pos + 1) && continuation(pos + 2) &&
        continuation(pos + 3)) {
        length = 4;
        return ((lead & 0x07) << 18) |
               ((static_cast<unsigned char>(text[pos + 1]) & 0x3F) << 12) |
               ((static_cast<unsigned char>(text[pos + 2]) & 0x3F) << 6) |
               (static_cast<unsigned char>(text[pos + 3]) & 0x3F);
    }
    length = 1;
    return lead;
}

int fallback_width(uint32_t cp) {
    if (cp == 0)
        return 0;
    if (cp < 32 || (cp >= 0x7f && cp < 0xa0))
        return 0;
    if ((cp >= 0x0300 && cp <= 0x036F) || (cp >= 0x1AB0 && cp <= 0x1AFF) ||
        (cp >= 0x1DC0 && cp <= 0x1DFF) || (cp >= 0x20D0 && cp <= 0x20FF) ||
        (cp >= 0xFE00 && cp <= 0xFE0F) || (cp >= 0xFE20 && cp <= 0xFE2F))
        return 0;
    if ((cp >= 0x1100 && cp <= 0x115F) || (cp >= 0x2E80 && cp <= 0xA4CF) ||
        (cp >= 0xAC00 && cp <= 0xD7A3) || (cp >= 0xF900 && cp <= 0xFAFF) ||
        (cp >= 0xFE10 && cp <= 0xFE19) || (cp >= 0xFE30 && cp <= 0xFE6F) ||
        (cp >= 0xFF00 && cp <= 0xFF60) || (cp >= 0xFFE0 && cp <= 0xFFE6) ||
        (cp >= 0x1F300 && cp <= 0x1FAFF) || (cp >= 0x20000 && cp <= 0x3FFFD))
        return 2;
    return 1;
}

int codepoint_width(uint32_t cp) {
    int width = wcwidth(static_cast<wchar_t>(cp));
    if (width >= 0 && cp < 0x110000 && width <= 2)
        return width;
    return fallback_width(cp);
}

std::string encode_utf8(uint32_t cp) {
    std::string out;
    if (cp < 0x80) {
        out += static_cast<char>(cp);
    } else if (cp < 0x800) {
        out += static_cast<char>(0xC0 | (cp >> 6));
        out += static_cast<char>(0x80 | (cp & 0x3F));
    } else if (cp < 0x10000) {
        out += static_cast<char>(0xE0 | (cp >> 12));
        out += static_cast<char>(0x80 | ((cp >> 6) & 0x3F));
        out += static_cast<char>(0x80 | (cp & 0x3F));
    } else {
        out += static_cast<char>(0xF0 | (cp >> 18));
        out += static_cast<char>(0x80 | ((cp >> 12) & 0x3F));
        out += static_cast<char>(0x80 | ((cp >> 6) & 0x3F));
        out += static_cast<char>(0x80 | (cp & 0x3F));
    }
    return out;
}
} // namespace

namespace CanvasUtil {
size_t display_width(const std::string& text) {
    std::setlocale(LC_ALL, "");
    std::string clean = Term::strip_ansi(text);
    size_t width = 0;
    for (size_t i = 0; i < clean.size();) {
        size_t len = 0;
        uint32_t cp = decode_utf8(clean, i, len);
        int w = codepoint_width(cp);
        if (w > 0)
            width += static_cast<size_t>(w);
        i += len;
    }
    return width;
}

std::string fit_text(const std::string& text, int max_width) {
    if (max_width <= 0)
        return "";
    std::string clean = Term::strip_ansi(text);
    if (display_width(clean) <= static_cast<size_t>(max_width))
        return clean;
    if (max_width <= 3)
        return utf8_substr(clean, 0, max_width);
    return utf8_substr(clean, 0, max_width - 3) + "...";
}

std::string utf8_substr(const std::string& text, int start_col, int max_width) {
    std::setlocale(LC_ALL, "");
    std::string clean = Term::strip_ansi(text);
    std::string out;
    int col = 0;
    for (size_t i = 0; i < clean.size();) {
        size_t len = 0;
        uint32_t cp = decode_utf8(clean, i, len);
        int w = codepoint_width(cp);
        if (col >= start_col && col - start_col + w <= max_width && w > 0)
            out += clean.substr(i, len);
        if (w > 0)
            col += w;
        if (col >= start_col + max_width)
            break;
        i += len;
    }
    return out;
}

std::vector<std::string> wrap_text(const std::string& text, int width) {
    std::vector<std::string> result;
    if (width <= 0) {
        result.push_back(text);
        return result;
    }
    std::string clean = Term::strip_ansi(text);
    std::istringstream paragraphs(clean);
    std::string paragraph;
    bool first_paragraph = true;
    while (std::getline(paragraphs, paragraph)) {
        if (!first_paragraph)
            result.push_back("");
        first_paragraph = false;
        if (paragraph.empty()) {
            result.push_back("");
            continue;
        }
        std::istringstream words(paragraph);
        std::string word;
        std::string line;
        while (words >> word) {
            size_t candidate_width = display_width(line) + (line.empty() ? 0 : 1) + display_width(word);
            if (candidate_width <= static_cast<size_t>(width)) {
                if (!line.empty())
                    line += " ";
                line += word;
                continue;
            }
            if (!line.empty()) {
                result.push_back(line);
                line.clear();
            }
            while (display_width(word) > static_cast<size_t>(width)) {
                std::string piece = utf8_substr(word, 0, width);
                if (piece.empty())
                    break;
                result.push_back(piece);
                word = utf8_substr(word, width, static_cast<int>(display_width(word)));
            }
            line = word;
        }
        if (!line.empty())
            result.push_back(line);
    }
    if (result.empty())
        result.push_back("");
    return result;
}
} // namespace CanvasUtil

Canvas::Canvas(int width, int height)
    : width_(std::max(1, width)), height_(std::max(1, height)),
      cells_(static_cast<size_t>(width_) * static_cast<size_t>(height_)) {
    std::setlocale(LC_ALL, "");
    clear();
}

Cell* Canvas::at(int x, int y) {
    if (x < 0 || y < 0 || x >= width_ || y >= height_)
        return nullptr;
    return &cells_[static_cast<size_t>(y) * static_cast<size_t>(width_) + static_cast<size_t>(x)];
}

const Cell* Canvas::at(int x, int y) const {
    if (x < 0 || y < 0 || x >= width_ || y >= height_)
        return nullptr;
    return &cells_[static_cast<size_t>(y) * static_cast<size_t>(width_) + static_cast<size_t>(x)];
}

void Canvas::clear(Role bg) {
    for (Cell& cell : cells_) {
        cell.glyph = " ";
        cell.fg = Role::Foreground;
        cell.bg = bg;
        cell.attr = AttrNone;
        cell.continuation = false;
    }
}

void Canvas::put(int x, int y, const std::string& text, Role fg, Role bg, int attr,
                 int max_width) {
    if (y < 0 || y >= height_)
        return;
    std::string clean = Term::strip_ansi(text);
    int limit = max_width >= 0 ? std::min(width_, x + max_width) : width_;
    int cursor = x;
    for (size_t i = 0; i < clean.size();) {
        size_t len = 0;
        uint32_t cp = decode_utf8(clean, i, len);
        i += len;
        int w = codepoint_width(cp);
        if (w == 0)
            continue;
        if (cursor >= limit)
            break;
        if (cursor + w > limit)
            break;
        if (Cell* cell = at(cursor, y)) {
            cell->glyph = encode_utf8(cp);
            cell->fg = fg;
            cell->bg = bg;
            cell->attr = attr;
            cell->continuation = false;
        }
        if (w == 2) {
            if (Cell* next = at(cursor + 1, y)) {
                next->glyph.clear();
                next->fg = fg;
                next->bg = bg;
                next->attr = attr;
                next->continuation = true;
            }
        }
        cursor += w;
    }
}

void Canvas::put_center(int y, const std::string& text, Role fg, Role bg, int attr) {
    size_t text_width = CanvasUtil::display_width(text);
    int x = text_width >= static_cast<size_t>(width_)
                 ? 0
                 : (width_ - static_cast<int>(text_width)) / 2;
    put(x, y, text, fg, bg, attr);
}

void Canvas::fill(int x, int y, int w, int h, Role fg, Role bg, const std::string& glyph) {
    for (int row = y; row < y + h; ++row) {
        for (int col = x; col < x + w; ++col) {
            if (Cell* cell = at(col, row)) {
                cell->glyph = glyph;
                cell->fg = fg;
                cell->bg = bg;
                cell->attr = AttrNone;
                cell->continuation = false;
            }
        }
    }
}

void Canvas::box(int x, int y, int w, int h, const std::string& title, Role border, Role bg,
                 Role title_color, bool unicode) {
    if (w < 2 || h < 2)
        return;
    fill(x, y, w, h, Role::Foreground, bg);
    std::string tl = unicode ? "╭" : "+";
    std::string tr = unicode ? "╮" : "+";
    std::string bl = unicode ? "╰" : "+";
    std::string br = unicode ? "╯" : "+";
    std::string hz = unicode ? "─" : "-";
    std::string vt = unicode ? "│" : "|";
    std::string hline;
    for (int i = 0; i < w - 2; ++i)
        hline += hz;
    put(x, y, tl + hline + tr, border, bg);
    put(x, y + h - 1, bl + hline + br, border, bg);
    for (int row = y + 1; row < y + h - 1; ++row) {
        put(x, row, vt, border, bg);
        put(x + w - 1, row, vt, border, bg);
    }
    if (!title.empty()) {
        std::string label = " " + CanvasUtil::fit_text(title, w - 6) + " ";
        int tx = x + std::max(1, (w - static_cast<int>(CanvasUtil::display_width(label))) / 2);
        put(tx, y, label, title_color, bg, AttrBold);
    }
}

int Canvas::put_wrapped(int x, int y, int w, int max_h, const std::string& text, Role fg,
                        Role bg, int attr) {
    if (w <= 0 || max_h <= 0)
        return 0;
    auto lines = CanvasUtil::wrap_text(text, w);
    int drawn = 0;
    for (const auto& line : lines) {
        if (drawn >= max_h)
            break;
        put(x, y + drawn, line, fg, bg, attr);
        ++drawn;
    }
    return drawn;
}

void Canvas::draw_log(int x, int y, int w, int h, const std::vector<std::string>& lines, long top,
                      const Theme& theme, Role bg) {
    int show = std::min(h, static_cast<int>(lines.size()));
    for (int i = 0; i < show; ++i) {
        long idx = top + i;
        if (idx < 0 || idx >= static_cast<long>(lines.size()))
            continue;
        const std::string& line = lines[static_cast<size_t>(idx)];
        Role fg = Role::Foreground;
        if (line.find("[ERR]") != std::string::npos || line.find("[FATAL]") != std::string::npos)
            fg = Role::Error;
        else if (line.find("[WARN]") != std::string::npos)
            fg = Role::Warn;
        else if (line.find("[OK]") != std::string::npos)
            fg = Role::Ok;
        else if (line.find("[SKIP]") != std::string::npos)
            fg = Role::Skipped;
        else if (line.find("[INFO]") != std::string::npos)
            fg = Role::Secondary;
        put(x, y + i, CanvasUtil::fit_text(line, w), fg, bg);
    }
    (void)theme;
}

std::string Canvas::render(const Theme& theme) const {
    std::ostringstream out;
    out << "\x1b[H";
    if (theme.reset().empty() && !theme.style_enabled()) {
        for (int y = 0; y < height_; ++y) {
            if (y > 0)
                out << "\r\n";
            for (int x = 0; x < width_; ++x) {
                const Cell* cell = at(x, y);
                if (!cell || cell->continuation)
                    continue;
                out << (cell->glyph.empty() ? " " : cell->glyph);
            }
        }
        return out.str();
    }
    for (int y = 0; y < height_; ++y) {
        if (y > 0)
            out << "\x1b[" << (y + 1) << ";1H";
        Role current_fg = Role::Count;
        Role current_bg = Role::Count;
        int current_attr = -1;
        for (int x = 0; x < width_; ++x) {
            const Cell* cell = at(x, y);
            if (!cell || cell->continuation)
                continue;
            if (cell->fg != current_fg || cell->bg != current_bg ||
                cell->attr != current_attr) {
                out << theme.reset();
                out << theme.sgr(cell->fg);
                out << theme.bg(cell->bg);
                out << theme.attr(cell->attr);
                current_fg = cell->fg;
                current_bg = cell->bg;
                current_attr = cell->attr;
            }
            out << (cell->glyph.empty() ? " " : cell->glyph);
        }
        if (theme.style_enabled())
            out << theme.reset();
    }
    return out.str();
}
