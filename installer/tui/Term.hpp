#pragma once

#include <string>
#include <termios.h>

namespace Term {
struct Caps {
    bool tty = false;
    bool color = false;
    bool unicode = true;
    bool ssh = false;
    bool dumb = false;
    bool screen_reader = false;
    bool light = false;
    int depth = 0; // 0 none, 1 basic 16, 2 256, 3 truecolor
    int width = 80;
    int height = 24;
};

extern termios initial_settings;
extern bool initialized;
extern bool raw_mode;

bool is_tty();
void get_size();
Caps detect_caps();
void init(bool alternate_screen);
void restore();
void suspend();
void resume();
std::string strip_ansi(const std::string& text);
} // namespace Term
