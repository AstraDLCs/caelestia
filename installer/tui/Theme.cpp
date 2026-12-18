#include "Theme.hpp"

#include <algorithm>
#include <cstdlib>
#include <fstream>
#include <limits>
#include <sstream>

namespace {
uint8_t clamp_byte(int value) {
    return static_cast<uint8_t>(std::clamp(value, 0, 255));
}

Rgb mix(const Rgb& a, const Rgb& b, double amount) {
    return {clamp_byte(static_cast<int>(a.r * (1.0 - amount) + b.r * amount)),
            clamp_byte(static_cast<int>(a.g * (1.0 - amount) + b.g * amount)),
            clamp_byte(static_cast<int>(a.b * (1.0 - amount) + b.b * amount))};
}

const Rgb kAnsi16[16] = {
    {0, 0, 0},       {170, 0, 0},     {0, 170, 0},     {170, 85, 0},
    {0, 0, 170},     {170, 0, 170},   {0, 170, 170},   {170, 170, 170},
    {85, 85, 85},    {255, 85, 85},   {85, 255, 85},   {255, 255, 85},
    {85, 85, 255},   {255, 85, 255},  {85, 255, 255},  {255, 255, 255},
};

int color_distance(const Rgb& a, const Rgb& b) {
    int dr = static_cast<int>(a.r) - b.r;
    int dg = static_cast<int>(a.g) - b.g;
    int db = static_cast<int>(a.b) - b.b;
    return dr * dr * 2 + dg * dg * 4 + db * db * 3;
}
} // namespace

bool Theme::parse_hex(const std::string& value, Rgb& out) const {
    if (value.size() != 7 || value[0] != '#')
        return false;
    try {
        out.r = static_cast<uint8_t>(std::stoi(value.substr(1, 2), nullptr, 16));
        out.g = static_cast<uint8_t>(std::stoi(value.substr(3, 2), nullptr, 16));
        out.b = static_cast<uint8_t>(std::stoi(value.substr(5, 2), nullptr, 16));
        return true;
    } catch (...) {
        return false;
    }
}

bool Theme::load(const std::string& path, std::string& error) {
    palette_.clear();
    glyphs_.clear();
    splash_art_.clear();
    splash_art_ascii_.clear();
    errors_.clear();

    std::ifstream file(path);
    if (!file.is_open()) {
        error = "could not open " + path;
        errors_.push_back(error);
        return false;
    }
    try {
        nlohmann::json data = nlohmann::json::parse(file);
        if (!data.is_object()) {
            error = "theme data is not an object";
            errors_.push_back(error);
            return false;
        }
        const auto palette_key = data.contains("palette") ? "palette" : "colors";
        if (data.contains(palette_key) && data[palette_key].is_object()) {
            for (auto it = data[palette_key].begin(); it != data[palette_key].end(); ++it) {
                if (!it.value().is_string())
                    continue;
                Rgb color;
                if (parse_hex(it.value().get<std::string>(), color))
                    palette_[it.key()] = color;
            }
        }
        if (data.contains("glyphs") && data["glyphs"].is_object()) {
            for (auto it = data["glyphs"].begin(); it != data["glyphs"].end(); ++it) {
                if (it.value().is_string() && !it.value().get<std::string>().empty())
                    glyphs_[it.key()] = it.value().get<std::string>();
            }
        }
        if (data.contains("splash_screen") && data["splash_screen"].is_object()) {
            const auto& splash = data["splash_screen"];
            if (splash.contains("art") && splash["art"].is_array()) {
                for (const auto& line : splash["art"])
                    if (line.is_string())
                        splash_art_.push_back(line.get<std::string>());
            }
            if (splash.contains("art_ascii") && splash["art_ascii"].is_array()) {
                for (const auto& line : splash["art_ascii"])
                    if (line.is_string())
                        splash_art_ascii_.push_back(line.get<std::string>());
            }
            if (splash.contains("author") && splash["author"].is_string())
                author_ = splash["author"].get<std::string>();
            if (splash.contains("co_author") && splash["co_author"].is_string())
                co_author_ = splash["co_author"].get<std::string>();
        }
        if (palette_.find("surface") == palette_.end() ||
            palette_.find("on_surface") == palette_.end()) {
            error = "theme palette does not define surface and on_surface";
            errors_.push_back(error);
            return false;
        }
        return true;
    } catch (const std::exception& e) {
        error = std::string("theme data could not be parsed: ") + e.what();
        errors_.push_back(error);
        return false;
    }
}

void Theme::configure(const Term::Caps& caps, bool no_color, int glyph_pref, int style_pref) {
    no_color_ = no_color;
    light_ = caps.light;
    depth_ = no_color ? 0 : caps.depth;
    color_enabled_ = depth_ > 0;
    style_enabled_ = caps.tty && !caps.dumb;

    if (style_pref == 1)
        rich_ = false;
    else if (style_pref == 2)
        rich_ = true;
    else
        rich_ = !caps.dumb;

    if (glyph_pref == 1)
        unicode_ = false;
    else if (glyph_pref == 2)
        unicode_ = true;
    else
        unicode_ = caps.unicode;

    if (!rich_) {
        unicode_ = false;
        depth_ = 0;
        color_enabled_ = false;
    }
}

Rgb Theme::role_color(Role role) const {
    auto get = [&](const std::string& name, const Rgb& fallback) -> Rgb {
        auto it = palette_.find(name);
        return it != palette_.end() ? it->second : fallback;
    };
    const Rgb surface = get("surface", {8, 17, 16});
    const Rgb on_surface = get("on_surface", {224, 236, 234});
    const Rgb primary = get("primary", {168, 220, 214});
    const Rgb accent = get("accent", {99, 230, 220});
    const Rgb container = get("container", {28, 68, 66});
    const Rgb muted = get("muted", {127, 145, 142});
    const Rgb success = get("success", {154, 217, 184});
    const Rgb warning = get("warning", {234, 203, 122});
    const Rgb error = get("error", {255, 127, 118});

    Rgb result = on_surface;
    switch (role) {
    case Role::Default:
        result = on_surface;
        break;
    case Role::Surface:
        result = surface;
        break;
    case Role::Panel:
        result = palette_.count("panel") ? get("panel", surface) : mix(surface, container, 0.2);
        break;
    case Role::Foreground:
    case Role::OnSurface:
        result = on_surface;
        break;
    case Role::Muted:
        result = muted;
        break;
    case Role::Rule:
        result = palette_.count("rule") ? get("rule", muted) : mix(muted, surface, 0.55);
        break;
    case Role::Primary:
        result = primary;
        break;
    case Role::Accent:
        result = accent;
        break;
    case Role::Secondary:
        result = get("secondary", {168, 198, 194});
        break;
    case Role::Tertiary:
        result = get("tertiary", {207, 233, 255});
        break;
    case Role::Container:
        result = container;
        break;
    case Role::Ok:
        result = success;
        break;
    case Role::Warn:
        result = warning;
        break;
    case Role::Error:
        result = error;
        break;
    case Role::Ignored:
        result = palette_.count("ignored") ? get("ignored", warning) : warning;
        break;
    case Role::Skipped:
        result = palette_.count("skipped") ? get("skipped", muted) : muted;
        break;
    case Role::OnAccent:
        result = palette_.count("on_accent") ? get("on_accent", on_surface) : on_surface;
        break;
    default:
        result = on_surface;
        break;
    }
    if (light_) {
        if (role == Role::Surface)
            return get("on_surface", {220, 232, 230});
        if (role == Role::Panel)
            return mix(get("on_surface", {220, 232, 230}), container, 0.25);
        if (role == Role::Foreground || role == Role::OnSurface || role == Role::Default)
            return surface;
        if (role == Role::OnAccent)
            return on_surface;
        if (role == Role::Rule)
            return mix(muted, on_surface, 0.35);
    }
    return result;
}

int Theme::rgb_to_256(const Rgb& c) {
    if (c.r == c.g && c.g == c.b) {
        if (c.r < 8)
            return 16;
        if (c.r >= 248)
            return 231;
        return 232 + (static_cast<int>(c.r) - 8) / 10;
    }
    auto to_level = [](uint8_t v) {
        if (v < 48)
            return 0;
        if (v < 115)
            return 1;
        return (static_cast<int>(v) - 35) / 40;
    };
    int r = to_level(c.r), g = to_level(c.g), b = to_level(c.b);
    return 16 + 36 * r + 6 * g + b;
}

int Theme::rgb_to_16(const Rgb& c) {
    int best = 0;
    int best_distance = std::numeric_limits<int>::max();
    for (int i = 0; i < 16; ++i) {
        int d = color_distance(c, kAnsi16[i]);
        if (d < best_distance) {
            best_distance = d;
            best = i;
        }
    }
    return best;
}

std::string Theme::sgr(Role role) const {
    if (!color_enabled_ || role == Role::Default)
        return "";
    Rgb c = role_color(role);
    if (depth_ >= 3)
        return "\x1b[38;2;" + std::to_string(c.r) + ";" + std::to_string(c.g) + ";" +
               std::to_string(c.b) + "m";
    if (depth_ == 2)
        return "\x1b[38;5;" + std::to_string(rgb_to_256(c)) + "m";
    int idx = rgb_to_16(c);
    if (idx < 8)
        return "\x1b[" + std::to_string(30 + idx) + "m";
    return "\x1b[" + std::to_string(90 + idx - 8) + "m";
}

std::string Theme::bg(Role role) const {
    if (!color_enabled_ || role == Role::Default)
        return "";
    Rgb c = role_color(role);
    if (depth_ >= 3)
        return "\x1b[48;2;" + std::to_string(c.r) + ";" + std::to_string(c.g) + ";" +
               std::to_string(c.b) + "m";
    if (depth_ == 2)
        return "\x1b[48;5;" + std::to_string(rgb_to_256(c)) + "m";
    int idx = rgb_to_16(c);
    if (idx < 8)
        return "\x1b[" + std::to_string(40 + idx) + "m";
    return "\x1b[" + std::to_string(100 + idx - 8) + "m";
}

std::string Theme::reset() const {
    return style_enabled_ ? "\x1b[0m" : "";
}

std::string Theme::attr(int attr_value) const {
    if (!style_enabled_)
        return "";
    std::string out;
    if (attr_value & AttrBold)
        out += "\x1b[1m";
    if (attr_value & AttrUnderline)
        out += "\x1b[4m";
    if (attr_value & AttrReverse)
        out += "\x1b[7m";
    return out;
}

std::string Theme::glyph(const std::string& name) const {
    static const std::map<std::string, std::pair<std::string, std::string>> fallbacks = {
        {"pending", {"○", "o"}},      {"running", {"◐", "@"}},
        {"ok", {"✓", "[OK]"}},        {"warn", {"⚠", "[WARN]"}},
        {"failed", {"✗", "[ERR]"}},   {"skipped", {"–", "-"}},
        {"ignored", {"~", "~"}},      {"checkbox_on", {"◉", "[x]"}},
        {"checkbox_off", {"○", "[ ]"}}, {"select_left", {"‹", "<"}},
        {"select_right", {"›", ">"}}, {"arrow", {"❯", ">"}},
        {"bullet", {"•", "*"}},       {"check", {"✓", "+"}},
        {"cross", {"✗", "x"}},        {"caution", {"⚠", "!"}},
        {"dot", {"·", "."}},          {"square", {"▪", "*"}},
        {"diamond", {"◆", "+"}},      {"bar", {"▌", "|"}},
        {"rule", {"─", "-"}},         {"up", {"↑", "^"}},
        {"down", {"↓", "v"}},
    };
    if (unicode_) {
        auto it = glyphs_.find(name);
        if (it != glyphs_.end())
            return it->second;
    }
    auto fit = fallbacks.find(name);
    if (fit == fallbacks.end())
        return "?";
    return unicode_ ? fit->second.first : fit->second.second;
}

std::string Theme::status_glyph(const std::string& status) const {
    if (status == "RUNNING")
        return glyph("running");
    if (status == "OK")
        return glyph("check");
    if (status == "WARN")
        return glyph("caution");
    if (status == "FAILED")
        return glyph("cross");
    if (status == "SKIPPED")
        return glyph("skipped");
    if (status == "IGNORED")
        return glyph("ignored");
    return glyph("pending");
}

std::string Theme::spinner(size_t frame) const {
    if (unicode_) {
        static const char* frames[] = {"⠋", "⠙", "⠹", "⠸"};
        return frames[frame % 4];
    }
    static const char* frames[] = {"|", "/", "-", "\\"};
    return frames[frame % 4];
}
