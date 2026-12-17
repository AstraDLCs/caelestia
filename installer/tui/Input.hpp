#pragma once

#include <cstddef>
#include <string>

namespace Input {
struct Decoded {
    std::string key;
    size_t consumed = 0;
    bool complete = false;
};

// Decodes one key, escape sequence, UTF-8 character, or bracketed paste from the front of
// `buffer`. Incomplete sequences return complete=false so the caller can read more bytes.
Decoded decode(const std::string& buffer);

// Blocks until a key is available or the timeout expires. Returns an empty string on timeout.
// A timeout of -1 blocks indefinitely.
std::string wait_key(int timeout_ms = -1);

bool is_text_input(const std::string& key);
void pop_last_utf8(std::string& value);
} // namespace Input
