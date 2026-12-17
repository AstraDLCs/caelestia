#include "Model.hpp"
#include "Globals.hpp"
#include "StepPolicy.hpp"
#include "json.hpp"

#include <algorithm>
#include <cerrno>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <ctime>
#include <filesystem>
#include <fstream>
#include <netdb.h>
#include <set>
#include <sstream>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <sys/utsname.h>
#include <unistd.h>

namespace fs = std::filesystem;

namespace Model {
namespace {
std::string read_small_file(const std::string& path) {
    std::ifstream file(path);
    if (!file)
        return "";
    std::ostringstream stream;
    stream << file.rdbuf();
    return stream.str();
}

std::string unquote(const std::string& value) {
    if (value.size() >= 2 &&
        ((value.front() == '"' && value.back() == '"') ||
         (value.front() == '\'' && value.back() == '\'')))
        return value.substr(1, value.size() - 2);
    return value;
}

bool executable_exists(const std::string& path) {
    return access(path.c_str(), X_OK) == 0;
}

std::string which(const std::string& name) {
    if (name.find('/') != std::string::npos)
        return executable_exists(name) ? name : "";
    const char* path_env = std::getenv("PATH");
    if (!path_env)
        return "";
    std::stringstream stream(path_env);
    std::string dir;
    while (std::getline(stream, dir, ':')) {
        if (dir.empty())
            continue;
        if (executable_exists(dir + "/" + name))
            return dir + "/" + name;
    }
    return "";
}

bool is_caelestia_installed() {
    if (const char* home = std::getenv("HOME")) {
        if (executable_exists(std::string(home) + "/.local/bin/caelestia"))
            return true;
    }
    return executable_exists("/usr/local/bin/caelestia") || executable_exists("/usr/bin/caelestia");
}

long long free_bytes_for_home() {
    const char* home = std::getenv("HOME");
    struct statvfs info {};
    if (statvfs(home ? home : "/", &info) != 0)
        return 0;
    return static_cast<long long>(info.f_bavail) * static_cast<long long>(info.f_frsize);
}

bool network_resolves() {
    struct addrinfo hints {};
    hints.ai_family = AF_UNSPEC;
    hints.ai_socktype = SOCK_STREAM;
    struct addrinfo* result = nullptr;
    int rc = getaddrinfo("github.com", "443", &hints, &result);
    if (result)
        freeaddrinfo(result);
    return rc == 0;
}
} // namespace

int Facts::blocker_count() const {
    int count = 0;
    for (const auto& finding : findings)
        if (finding.level == Finding::Level::Blocker)
            ++count;
    return count;
}

int Facts::warning_count() const {
    int count = 0;
    for (const auto& finding : findings)
        if (finding.level == Finding::Level::Warn)
            ++count;
    return count;
}

Facts detect_facts(const std::string& bundle_dir) {
    Facts facts;
    facts.arch = "unknown";
    struct utsname uts {};
    if (uname(&uts) == 0)
        facts.arch = uts.machine;
    facts.tty = isatty(STDIN_FILENO) && isatty(STDOUT_FILENO);
    facts.root = geteuid() == 0;
    facts.sudo = executable_exists("/usr/bin/sudo") || executable_exists("/bin/sudo");
    facts.installed = is_caelestia_installed();
    facts.sddm = fs::exists("/usr/bin/sddm") || fs::exists("/usr/share/sddm");
    facts.free_bytes = free_bytes_for_home();
    facts.network = network_resolves();
    if (const char* session = std::getenv("XDG_SESSION_TYPE"))
        facts.session_type = session;

    std::string os_release = read_small_file("/etc/os-release");
    std::istringstream lines(os_release);
    std::string line;
    while (std::getline(lines, line)) {
        auto pos = line.find('=');
        if (pos == std::string::npos)
            continue;
        std::string key = line.substr(0, pos);
        std::string value = unquote(line.substr(pos + 1));
        if (key == "ID")
            facts.distro_id = value;
        else if (key == "ID_LIKE")
            facts.distro_id += " " + value;
        else if (key == "NAME")
            facts.distro_pretty = value;
        else if (key == "VERSION_ID")
            facts.distro_version = value;
    }
    if (facts.distro_pretty.empty())
        facts.distro_pretty = facts.distro_id.empty() ? "unknown Linux" : facts.distro_id;

    auto has_distro = [&](const std::string& needle) {
        return facts.distro_id.find(needle) != std::string::npos;
    };
    if (has_distro("arch") || has_distro("endeavouros") || has_distro("manjaro") ||
        has_distro("garuda"))
        facts.base_distro = "arch";
    else if (has_distro("fedora") || has_distro("rhel") || has_distro("centos") ||
             has_distro("rocky") || has_distro("alma"))
        facts.base_distro = "fedora";
    else if (has_distro("debian") || has_distro("ubuntu") || has_distro("mint") ||
             has_distro("pop"))
        facts.base_distro = "debian";
    else
        facts.base_distro = "unknown";

    if (const char* override_distro = std::getenv("BASE_DISTRO")) {
        if (*override_distro) {
            facts.base_distro = override_distro;
            g_base_distro = override_distro;
        } else {
            g_base_distro = facts.base_distro;
        }
    } else {
        g_base_distro = facts.base_distro;
    }

    if (which("pacman").size())
        facts.package_manager = "pacman";
    else if (which("dnf").size())
        facts.package_manager = "dnf";
    else if (which("apt-get").size())
        facts.package_manager = "apt-get";

    const std::pair<const char*, const char*> tools[] = {
        {"git", "required"}, {"curl", "recommended"}, {"cmake", "recommended"},
        {"make", "recommended"}, {"g++", "recommended"},
    };
    for (const auto& [tool, level] : tools) {
        if (!which(tool).empty())
            continue;
        facts.tools_missing.push_back(tool);
        if (std::string(level) == "required")
            facts.findings.push_back({Finding::Level::Blocker,
                                      std::string("Missing required tool: ") + tool,
                                      "The installer needs " + std::string(tool) +
                                          " to run its steps.",
                                      "Install " + std::string(tool) + " and re-run the installer."});
    }

    if (facts.base_distro != "arch" && facts.base_distro != "fedora" &&
        facts.base_distro != "debian")
        facts.findings.push_back({Finding::Level::Blocker, "Unsupported distribution",
                                  "Could not map this distribution to Arch, Fedora or Debian.",
                                  "Use a supported distribution or set BASE_DISTRO=arch|fedora|debian."});
    if (facts.package_manager.empty())
        facts.findings.push_back({Finding::Level::Blocker, "No supported package manager",
                                  "pacman, dnf and apt-get were not found.",
                                  "Install a supported distribution or package manager."});
    if (!facts.root && !facts.sudo)
        facts.findings.push_back({Finding::Level::Blocker, "Administrator access unavailable",
                                  "The installer needs sudo or root to install packages and theme "
                                  "the system.",
                                  "Install sudo or run as root."});
    if (facts.arch != "x86_64" && facts.arch != "aarch64")
        facts.findings.push_back({Finding::Level::Warn, "Unusual architecture",
                                  "Detected architecture: " + facts.arch,
                                  "Prebuilt assets may not exist; local compilation may be needed."});
    if (facts.free_bytes > 0 && facts.free_bytes < 2LL * 1024 * 1024 * 1024)
        facts.findings.push_back({Finding::Level::Blocker, "Not enough free disk space",
                                  "Less than 2 GiB is free in the home filesystem.",
                                  "Free disk space and re-run the installer."});
    else if (facts.free_bytes > 0 && facts.free_bytes < 5LL * 1024 * 1024 * 1024)
        facts.findings.push_back({Finding::Level::Warn, "Low disk space",
                                  "Less than 5 GiB is free in the home filesystem.",
                                  "Free disk space if the package download fails."});
    if (!facts.network)
        facts.findings.push_back({Finding::Level::Warn, "Network lookup failed",
                                  "github.com could not be resolved.",
                                  "Check the network or proxy; package downloads may fail."});
    if (facts.installed)
        facts.findings.push_back({Finding::Level::Warn, "Caelestia is already installed",
                                  "Installing again will update and overwrite the current setup.",
                                  "Use Update to keep existing configuration where possible."});
    if (!facts.session_type.empty() && facts.session_type != "tty")
        facts.findings.push_back({Finding::Level::Info, "Desktop session is running",
                                  "Session type: " + facts.session_type,
                                  "Log out and back in after installation to activate changes."});
    if (!facts.tools_missing.empty())
        facts.findings.push_back({Finding::Level::Warn, "Recommended tools are missing",
                                  "Missing: " + [&]() {
                                      std::string list;
                                      for (size_t i = 0; i < facts.tools_missing.size(); ++i) {
                                          if (i)
                                              list += ", ";
                                          list += facts.tools_missing[i];
                                      }
                                      return list;
                                  }(),
                                  "Some steps may compile or download instead of using local "
                                  "tooling."});
    if (!bundle_dir.empty() && !file_exists(bundle_dir + "/scripts/00a-system-update.sh"))
        facts.findings.push_back({Finding::Level::Blocker, "Installer bundle is incomplete",
                                  "Step scripts were not found under " + bundle_dir + "/scripts.",
                                  "Re-run setup.sh to fetch the bundle."});
    return facts;
}

void refresh_findings(Facts& facts) {
    facts.installed = is_caelestia_installed();
    facts.network = network_resolves();
    facts.free_bytes = free_bytes_for_home();
    std::vector<Finding> old = facts.findings;
    std::vector<Finding> rebuilt;
    for (const auto& finding : old) {
        if (finding.title == "Caelestia is already installed" ||
            finding.title == "Network lookup failed" || finding.title == "Not enough free disk space" ||
            finding.title == "Low disk space")
            continue;
        rebuilt.push_back(finding);
    }
    if (facts.installed)
        rebuilt.push_back({Finding::Level::Warn, "Caelestia is already installed",
                           "Installing again will update and overwrite the current setup.",
                           "Use Update to keep existing configuration where possible."});
    if (!facts.network)
        rebuilt.push_back({Finding::Level::Warn, "Network lookup failed",
                           "github.com could not be resolved.",
                           "Check the network or proxy; package downloads may fail."});
    if (facts.free_bytes > 0 && facts.free_bytes < 2LL * 1024 * 1024 * 1024)
        rebuilt.push_back({Finding::Level::Blocker, "Not enough free disk space",
                           "Less than 2 GiB is free in the home filesystem.",
                           "Free disk space and re-run the installer."});
    else if (facts.free_bytes > 0 && facts.free_bytes < 5LL * 1024 * 1024 * 1024)
        rebuilt.push_back({Finding::Level::Warn, "Low disk space",
                           "Less than 5 GiB is free in the home filesystem.",
                           "Free disk space if the package download fails."});
    facts.findings = std::move(rebuilt);
}
} // namespace Model
