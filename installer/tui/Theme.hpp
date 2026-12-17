#pragma once

#include "Term.hpp"
#include "json.hpp"

#include <cstdint>
#include <map>
#include <string>
#include <vector>

enum class Role {
    Default = 0,
    Surface,
    Panel,
    Foreground,
    OnSurface,
    Muted,
    Rule,
    Primary,
    Accent,
    Secondary,
    Tertiary,
    Container,
    Ok,
    Warn,
    Error,
    Ignored,
    Skipped,
    OnAccent,
    Count
};

enum Attr : unsigned {
    AttrNone = 0,
    AttrBold = 1u << 0,
    AttrUnderline = 1u << 1,
    AttrReverse = 1u << 2,
};

struct Rgb {
    uint8_t r = 0;
    uint8_t g = 0;
    uint8_t b = 0;
};

class Theme {
  public:
    bool load(const std::string& path, std::string& error);
    void configure(const Term::Caps& caps, bool no_color, int glyph_pref, int style_pref);

    bool color_enabled() const { return color_enabled_; }
    bool style_enabled() const { return style_enabled_; }
    bool unicode() const { return unicode_; }
    bool rich() const { return rich_; }
    int depth() const { return depth_; }
    bool no_color() const { return no_color_; }

    std::string sgr(Role role) const;
    std::string bg(Role role) const;
    std::string reset() const;
    std::string attr(int attr) const;
    std::string glyph(const std::string& name) const;
    std::string status_glyph(const std::string& status) const;
    std::string spinner(size_t frame) const;
    const std::vector<std::string>& splash_art() const { return splash_art_; }
    const std::vector<std::string>& splash_art_ascii() const { return splash_art_ascii_; }
    const std::string& splash_author() const { return author_; }
    const std::string& splash_co_author() const { return co_author_; }
    const std::vector<std::string>& errors() const { return errors_; }

  private:
    Rgb role_color(Role role) const;
    bool parse_hex(const std::string& value, Rgb& out) const;
    static int rgb_to_256(const Rgb& c);
    static int rgb_to_16(const Rgb& c);

    std::map<std::string, Rgb> palette_;
    std::map<std::string, std::string> glyphs_;
    std::vector<std::string> splash_art_;
    std::vector<std::string> splash_art_ascii_;
    std::string author_ = "ladybug-me";
    std::string co_author_ = "0xSolanaceae";
    std::vector<std::string> errors_;

    bool color_enabled_ = true;
    bool style_enabled_ = true;
    bool unicode_ = true;
    bool rich_ = true;
    bool no_color_ = false;
    bool light_ = false;
    int depth_ = 3;
};
