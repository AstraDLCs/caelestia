#include "Globals.hpp"

#include <cstdlib>
#include <unistd.h>

volatile sig_atomic_t g_sigint_received = 0;
volatile sig_atomic_t g_sigterm_received = 0;
std::atomic<bool> g_resized{false};
std::atomic<bool> g_quit{false};
int g_term_width = 80;
int g_term_height = 24;
std::string g_base_distro = "unknown";
std::string g_bundle_dir = ".";
std::string g_sudo_bin_dir;
std::vector<std::string> g_startup_problems;
bool g_debug = false;

std::string xdg_config_home() {
    if (const char* path = std::getenv("XDG_CONFIG_HOME"))
        if (*path)
            return path;
    if (const char* home = std::getenv("HOME"))
        return std::string(home) + "/.config";
    return "/tmp/caelestia-config-" + std::to_string(static_cast<unsigned long>(getuid()));
}

std::string xdg_cache_home() {
    if (const char* path = std::getenv("XDG_CACHE_HOME"))
        if (*path)
            return path;
    if (const char* home = std::getenv("HOME"))
        return std::string(home) + "/.cache";
    return "/tmp/caelestia-cache-" + std::to_string(static_cast<unsigned long>(getuid()));
}

std::string xdg_cache_dir() {
    return xdg_cache_home() + "/caelestia-kde";
}

int run_shell(const std::string& command) {
    return std::system(command.c_str());
}
