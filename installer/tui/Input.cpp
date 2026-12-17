#include "Input.hpp"
#include "Globals.hpp"
#include "Term.hpp"

#include <algorithm>
#include <cerrno>
#include <csignal>
#include <poll.h>
#include <unistd.h>

extern volatile sig_atomic_t g_sigint_received;
extern volatile sig_atomic_t g_sigterm_received;

namespace Input {
namespace {
std::string g_pending;
constexpr int kEscapeTimeoutMs = 35;

std::string map_csi(const std::string& seq) {
    if (seq == "\x1b[A" || seq == "\x1bOA")
        return "KEY_up";
    if (seq == "\x1b[B" || seq == "\x1bOB")
        return "KEY_down";
    if (seq == "\x1b[C" || seq == "\x1bOC")
        return "KEY_right";
    if (seq == "\x1b[D" || seq == "\x1bOD")
        return "KEY_left";
    if (seq == "\x1b[H" || seq == "\x1bOH" || seq == "\x1b[1~" || seq == "\x1b[7~")
        return "KEY_home";
    if (seq == "\x1b[F" || seq == "\x1bOF" || seq == "\x1b[4~" || seq == "\x1b[8~")
        return "KEY_end";
    if (seq == "\x1b[Z")
        return "KEY_shift_tab";
    if (seq == "\x1b[5~")
        return "KEY_page_up";
    if (seq == "\x1b[6~")
        return "KEY_page_down";
    if (seq == "\x1b[3~")
        return "delete";
    if (seq == "\x1bOP" || seq == "\x1b[11~")
        return "F1";
    if (seq == "\x1bOQ" || seq == "\x1b[12~")
        return "F2";
    if (seq == "\x1bOR" || seq == "\x1b[13~")
        return "F3";
    if (seq == "\x1bOS" || seq == "\x1b[14~")
        return "F4";
    return "";
}

size_t csi_length(const std::string& buffer) {
    if (buffer.size() < 2 || buffer[0] != '\x1b' ||
        !(buffer[1] == '[' || buffer[1] == 'O'))
        return 0;
    for (size_t i = 2; i < buffer.size(); ++i) {
        unsigned char c = static_cast<unsigned char>(buffer[i]);
        if ((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || c == '~')
            return i + 1;
    }
    return 0;
}

bool read_more(int timeout_ms) {
    struct pollfd pfd {};
    pfd.fd = STDIN_FILENO;
    pfd.events = POLLIN;
    int ready = poll(&pfd, 1, timeout_ms);
    if (ready == 0)
        return false;
    if (ready < 0)
        return false;
    if (pfd.revents & (POLLERR | POLLNVAL)) {
        g_quit = true;
        return false;
    }
    if (pfd.revents & POLLIN) {
        char buf[512];
        ssize_t n = read(STDIN_FILENO, buf, sizeof(buf));
        if (n > 0) {
            g_pending.append(buf, static_cast<size_t>(n));
            return true;
        }
        if (n == 0) {
            g_quit = true;
            return false;
        }
        if (errno != EINTR && errno != EAGAIN && errno != EWOULDBLOCK)
            g_quit = true;
        return false;
    }
    if (pfd.revents & POLLHUP) {
        g_quit = true;
        return false;
    }
    return false;
}
} // namespace

Decoded decode(const std::string& buffer) {
    Decoded result;
    if (buffer.empty())
        return result;
    unsigned char first = static_cast<unsigned char>(buffer[0]);

    if (first == 0x1b) {
        if (buffer.size() == 1)
            return {"", 0, false};
        if (buffer.compare(1, 1, "[") == 0 || buffer.compare(1, 1, "O") == 0) {
            size_t len = csi_length(buffer);
            if (len == 0)
                return {"", 0, false};
            std::string seq = buffer.substr(0, len);
            if (seq == "\x1b[200~") {
                size_t end = buffer.find("\x1b[201~", len);
                if (end == std::string::npos)
                    return {"", 0, false};
                result.key = "paste:" + buffer.substr(len, end - len);
                result.consumed = end + 6;
                result.complete = true;
                return result;
            }
            std::string mapped = map_csi(seq);
            result.key = mapped.empty() ? "unknown" : mapped;
            result.consumed = len;
            result.complete = true;
            return result;
        }
        if (buffer.size() == 2) {
            // Alt+<key>: treat as the printable key with an alt_ prefix.
            result.key = "alt_" + buffer.substr(1, 1);
            result.consumed = 2;
            result.complete = true;
            return result;
        }
        result.key = "escape";
        result.consumed = 1;
        result.complete = true;
        return result;
    }

    if (first == '\r' || first == '\n') {
        result.key = "enter";
        result.consumed = 1;
        result.complete = true;
        return result;
    }
    if (first == '\t') {
        result.key = "tab";
        result.consumed = 1;
        result.complete = true;
        return result;
    }
    if (first == 0x7f || first == 0x08) {
        result.key = "backspace";
        result.consumed = 1;
        result.complete = true;
        return result;
    }
    if (first == 0x03) {
        result.key = "ctrl_c";
        result.consumed = 1;
        result.complete = true;
        return result;
    }
    if (first == 0x1a) {
        result.key = "ctrl_z";
        result.consumed = 1;
        result.complete = true;
        return result;
    }
    if (first == 0x0c) {
        result.key = "ctrl_l";
        result.consumed = 1;
        result.complete = true;
        return result;
    }
    if (first == 0x14) {
        result.key = "ctrl_t";
        result.consumed = 1;
        result.complete = true;
        return result;
    }
    if (first < 0x20) {
        result.key = "";
        result.consumed = 1;
        result.complete = true;
        return result;
    }

    size_t len = 1;
    if ((first & 0xE0) == 0xC0)
        len = 2;
    else if ((first & 0xF0) == 0xE0)
        len = 3;
    else if ((first & 0xF8) == 0xF0)
        len = 4;
    if (buffer.size() < len)
        return {"", 0, false};
    result.key = buffer.substr(0, len);
    result.consumed = len;
    result.complete = true;
    return result;
}

bool is_text_input(const std::string& key) {
    if (key.empty())
        return false;
    unsigned char first = static_cast<unsigned char>(key[0]);
    if (first < 0x20 || first == 0x7f)
        return false;
    size_t len = 1;
    uint32_t cp = first;
    if ((first & 0xE0) == 0xC0) {
        len = 2;
        cp = first & 0x1F;
    } else if ((first & 0xF0) == 0xE0) {
        len = 3;
        cp = first & 0x0F;
    } else if ((first & 0xF8) == 0xF0) {
        len = 4;
        cp = first & 0x07;
    } else if (first >= 0x80) {
        return false;
    }
    if (key.size() != len)
        return false;
    for (size_t i = 1; i < len; ++i) {
        unsigned char byte = static_cast<unsigned char>(key[i]);
        if ((byte & 0xC0) != 0x80)
            return false;
        cp = (cp << 6) | (byte & 0x3F);
    }
    if ((len == 2 && cp < 0x80) || (len == 3 && cp < 0x800) || (len == 4 && cp < 0x10000))
        return false;
    if (cp > 0x10FFFF || (cp >= 0xD800 && cp <= 0xDFFF))
        return false;
    if (cp < 0x20 || cp == 0x7f || (cp >= 0x80 && cp < 0xA0))
        return false;
    return true;
}

void pop_last_utf8(std::string& value) {
    if (value.empty())
        return;
    size_t index = value.size() - 1;
    while (index > 0 && (static_cast<unsigned char>(value[index]) & 0xC0) == 0x80)
        --index;
    value.erase(index);
}

std::string wait_key(int timeout_ms) {
    while (!g_quit) {
        if (g_sigint_received || g_sigterm_received) {
            g_quit = true;
            return "signal_interrupt";
        }
        if (!g_pending.empty()) {
            Decoded decoded = decode(g_pending);
            if (decoded.complete) {
                g_pending.erase(0, decoded.consumed);
                if (decoded.key.empty())
                    continue;
                return decoded.key;
            }
            if (g_pending.size() == 1 && g_pending[0] == '\x1b') {
                if (read_more(kEscapeTimeoutMs))
                    continue;
                g_pending.clear();
                return "escape";
            }
            if (read_more(timeout_ms >= 0 ? std::min(timeout_ms, kEscapeTimeoutMs) : kEscapeTimeoutMs))
                continue;
            if (timeout_ms >= 0)
                return "";
            g_pending.clear();
            continue;
        }
        if (!read_more(timeout_ms))
            return "";
    }
    return "";
}
} // namespace Input
