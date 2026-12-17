#include "Term.hpp"
#include "Globals.hpp"

#include <clocale>
#include <csignal>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <iostream>
#include <langinfo.h>
#include <sys/ioctl.h>
#include <unistd.h>

namespace Term {
termios initial_settings;
bool initialized = false;
bool raw_mode = false;

namespace {
bool g_alt_screen = false;

bool env_set(const char* name) {
    const char* value = std::getenv(name);
    return value && *value;
}

bool utf8_locale() {
    const char* codeset = nl_langinfo(CODESET);
    if (codeset && (std::strstr(codeset, "UTF") || std::strstr(codeset, "utf")))
        return true;
    for (const char* name : {"LC_ALL", "LC_CTYPE", "LANG"}) {
        const char* value = std::getenv(name);
        if (value && (std::strstr(value, "UTF-8") || std::strstr(value, "utf8") ||
                      std::strstr(value, "UTF")))
            return true;
    }
    return false;
}
} // namespace

bool is_tty() {
    return isatty(STDIN_FILENO) && isatty(STDOUT_FILENO);
}

void get_size() {
    winsize wsize{};
    if (ioctl(STDOUT_FILENO, TIOCGWINSZ, &wsize) >= 0 && wsize.ws_col > 0) {
        g_term_width = wsize.ws_col;
        g_term_height = wsize.ws_row > 0 ? wsize.ws_row : 24;
        return;
    }
    int fd = open("/dev/tty", O_RDONLY | O_CLOEXEC);
    if (fd != -1) {
        if (ioctl(fd, TIOCGWINSZ, &wsize) >= 0 && wsize.ws_col > 0) {
            g_term_width = wsize.ws_col;
            g_term_height = wsize.ws_row > 0 ? wsize.ws_row : 24;
        }
        close(fd);
        return;
    }
    if (const char* cols = std::getenv("COLUMNS")) {
        int value = std::atoi(cols);
        if (value > 0)
            g_term_width = value;
    }
    if (const char* lines = std::getenv("LINES")) {
        int value = std::atoi(lines);
        if (value > 0)
            g_term_height = value;
    }
}

Caps detect_caps() {
    std::setlocale(LC_ALL, "");
    Caps caps;
    get_size();
    caps.tty = is_tty();
    caps.width = g_term_width;
    caps.height = g_term_height;
    caps.ssh = env_set("SSH_TTY") || env_set("SSH_CONNECTION") || env_set("SSH_CLIENT");
    const char* term_env = std::getenv("TERM");
    caps.dumb = !term_env || std::strcmp(term_env, "dumb") == 0;
    caps.unicode = utf8_locale();
    caps.screen_reader = env_set("CAELESTIA_TUI_SCREEN_READER") || caps.dumb;
    if (const char* fgbg = std::getenv("COLORFGBG")) {
        const char* last = std::strrchr(fgbg, ';');
        if (last && std::atoi(last + 1) >= 7)
            caps.light = true;
    }
    if (env_set("CAELESTIA_TUI_LIGHT"))
        caps.light = true;

    bool no_color = env_set("NO_COLOR");
    if (!caps.tty || caps.dumb || no_color) {
        caps.color = false;
        caps.depth = 0;
    } else {
        const char* colorterm = std::getenv("COLORTERM");
        const char* term_name = term_env ? term_env : "";
        if (colorterm && (std::strstr(colorterm, "truecolor") || std::strstr(colorterm, "24bit"))) {
            caps.depth = 3;
        } else if (std::strstr(term_name, "256color") || std::strstr(term_name, "direct")) {
            caps.depth = 2;
        } else if (env_set("FORCE_COLOR")) {
            caps.depth = 1;
        } else {
            caps.depth = 1;
        }
        caps.color = caps.depth > 0;
    }
    return caps;
}

void init(bool alternate_screen) {
    if (!raw_mode && isatty(STDIN_FILENO)) {
        tcgetattr(STDIN_FILENO, &initial_settings);
        termios settings = initial_settings;
        settings.c_lflag &= ~(ECHO | ICANON | ISIG | IEXTEN);
        settings.c_iflag &= ~(IXON | ICRNL);
        settings.c_cc[VMIN] = 0;
        settings.c_cc[VTIME] = 0;
        tcsetattr(STDIN_FILENO, TCSANOW, &settings);
        raw_mode = true;
    }
    if (!initialized && alternate_screen && isatty(STDOUT_FILENO)) {
        std::cout << "\x1b[?1049h\x1b[?25l\x1b[?2004h\x1b[2J\x1b[H" << std::flush;
        initialized = true;
        g_alt_screen = true;
    }
    static bool atexit_registered = false;
    if (!atexit_registered) {
        atexit(restore);
        atexit_registered = true;
    }
}

void restore() {
    if (raw_mode) {
        tcsetattr(STDIN_FILENO, TCSANOW, &initial_settings);
        raw_mode = false;
    }
    if (initialized) {
        std::cout << "\x1b[?2004l\x1b[0m";
        if (g_alt_screen)
            std::cout << "\x1b[?1049l";
        std::cout << "\x1b[?25h" << std::flush;
        initialized = false;
        g_alt_screen = false;
    }
}

void suspend() {
    restore();
    signal(SIGTSTP, SIG_DFL);
    raise(SIGTSTP);
    init(true);
}

void resume() {
    init(true);
}

std::string strip_ansi(const std::string& text) {
    std::string out;
    out.reserve(text.size());
    for (size_t i = 0; i < text.size(); ++i) {
        unsigned char c = static_cast<unsigned char>(text[i]);
        if (c == 0x1b) {
            if (i + 1 < text.size() && text[i + 1] == '[') {
                i += 2;
                while (i < text.size()) {
                    char final = text[i];
                    if ((final >= 'A' && final <= 'Z') || (final >= 'a' && final <= 'z') ||
                        final == '~')
                        break;
                    ++i;
                }
            } else if (i + 1 < text.size() && text[i + 1] == ']') {
                i += 2;
                while (i < text.size() && text[i] != '\x07' &&
                       !(text[i] == '\x1b' && i + 1 < text.size() && text[i + 1] == '\\'))
                    ++i;
                if (i < text.size() && text[i] == '\x1b')
                    ++i;
            } else if (i + 1 < text.size()) {
                ++i;
            }
            continue;
        }
        out += static_cast<char>(c);
    }
    return out;
}
} // namespace Term
