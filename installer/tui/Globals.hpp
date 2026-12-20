#pragma once

#include <atomic>
#include <csignal>
#include <string>
#include <vector>

extern volatile sig_atomic_t g_sigint_received;
extern volatile sig_atomic_t g_sigterm_received;
extern std::atomic<bool> g_resized;
extern std::atomic<bool> g_quit;
extern int g_term_width;
extern int g_term_height;
extern std::string g_base_distro;
extern std::string g_bundle_dir;
extern std::string g_sudo_bin_dir;
extern std::vector<std::string> g_startup_problems;
extern bool g_debug;

std::string xdg_config_home();
std::string xdg_cache_home();
std::string xdg_cache_dir();
int run_shell(const std::string& command);
