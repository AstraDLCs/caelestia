#include "Auth.hpp"
#include "Model.hpp"
#include "Sudo.hpp"

#include <algorithm>
#include <cerrno>
#include <chrono>
#include <csignal>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <fstream>
#include <sstream>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>
#include <vector>

namespace Auth {
namespace {
bool trusted_executable(const std::string& path) {
    if (path.empty() || path[0] != '/')
        return false;
    struct stat st {};
    if (stat(path.c_str(), &st) != 0)
        return false;
    if (!S_ISREG(st.st_mode) || st.st_uid != 0)
        return false;
    if ((st.st_mode & 0022) != 0)
        return false;
    return access(path.c_str(), X_OK) == 0;
}

bool wait_for_child(pid_t child, int timeout_ms) {
    if (child < 0)
        return false;
    auto start = std::chrono::steady_clock::now();
    while (true) {
        int status = 0;
        pid_t result = waitpid(child, &status, WNOHANG);
        if (result == child)
            return WIFEXITED(status) && WEXITSTATUS(status) == 0;
        if (result < 0)
            return false;
        if (timeout_ms >= 0) {
            auto elapsed = std::chrono::duration_cast<std::chrono::milliseconds>(
                               std::chrono::steady_clock::now() - start)
                               .count();
            if (elapsed >= timeout_ms) {
                kill(-child, SIGTERM);
                kill(child, SIGTERM);
                usleep(100000);
                kill(-child, SIGKILL);
                kill(child, SIGKILL);
                waitpid(child, &status, 0);
                return false;
            }
        }
        usleep(20000);
    }
}
} // namespace

void secure_wipe(std::string& value) {
    if (!value.empty()) {
        volatile char* data = &value[0];
        for (size_t i = 0; i < value.size(); ++i)
            data[i] = 0;
    }
    value.clear();
}

std::string find_sudo() {
    for (const char* candidate : {"/usr/bin/sudo", "/bin/sudo"})
        if (trusted_executable(candidate))
            return candidate;
    return "";
}

bool sudo_cached() {
    std::string sudo = find_sudo();
    if (sudo.empty())
        return false;
    pid_t child = fork();
    if (child < 0)
        return false;
    if (child == 0) {
        int devnull = open("/dev/null", O_RDWR);
        if (devnull >= 0) {
            dup2(devnull, STDIN_FILENO);
            dup2(devnull, STDOUT_FILENO);
            dup2(devnull, STDERR_FILENO);
            if (devnull > 2)
                close(devnull);
        }
        execl(sudo.c_str(), "sudo", "-n", "true", static_cast<char*>(nullptr));
        _exit(127);
    }
    return wait_for_child(child, 10000);
}

bool verify_password(const std::string& password) {
    std::string sudo = find_sudo();
    if (sudo.empty())
        return false;
    int pipe_fds[2];
    if (pipe(pipe_fds) != 0)
        return false;
    pid_t child = fork();
    if (child < 0) {
        close(pipe_fds[0]);
        close(pipe_fds[1]);
        return false;
    }
    if (child == 0) {
        setpgid(0, 0);
        close(pipe_fds[1]);
        if (dup2(pipe_fds[0], STDIN_FILENO) < 0)
            _exit(127);
        close(pipe_fds[0]);
        int devnull = open("/dev/null", O_WRONLY);
        if (devnull >= 0) {
            dup2(devnull, STDOUT_FILENO);
            dup2(devnull, STDERR_FILENO);
            close(devnull);
        }
        execl(sudo.c_str(), "sudo", "-S", "-v", "-p", "", static_cast<char*>(nullptr));
        _exit(127);
    }
    close(pipe_fds[0]);
    struct sigaction ignore {}, previous {};
    ignore.sa_handler = SIG_IGN;
    sigaction(SIGPIPE, &ignore, &previous);
    std::string line = password + "\n";
    size_t written = 0;
    while (written < line.size()) {
        ssize_t n = write(pipe_fds[1], line.data() + written, line.size() - written);
        if (n < 0 && errno == EINTR)
            continue;
        if (n <= 0)
            break;
        written += static_cast<size_t>(n);
    }
    close(pipe_fds[1]);
    sigaction(SIGPIPE, &previous, nullptr);
    secure_wipe(line);
    if (written != password.size() + 1) {
        kill(-child, SIGKILL);
        kill(child, SIGKILL);
        waitpid(child, nullptr, 0);
        return false;
    }
    return wait_for_child(child, 15000);
}

std::string find_askpass() {
    if (const char* env = std::getenv("SUDO_ASKPASS")) {
        if (*env && trusted_executable(env))
            return env;
    }
    for (const char* candidate : {"/usr/bin/ksshaskpass", "/usr/lib/ssh/ksshaskpass",
                                  "/usr/libexec/ksshaskpass", "/usr/bin/lxqt-openssh-askpass",
                                  "/usr/bin/x11-ssh-askpass", "/usr/bin/ssh-askpass"}) {
        if (trusted_executable(candidate))
            return candidate;
    }
    return "";
}

bool run_sudo_askpass(const std::string& helper, bool create_refusing_helper) {
    std::string sudo = find_sudo();
    if (sudo.empty())
        return false;
    std::string helper_path = helper;
    std::string temp_path;
    if (create_refusing_helper) {
        char tmpl[] = "/tmp/caelestia-fprint-askpass.XXXXXX";
        int fd = mkstemp(tmpl);
        if (fd < 0)
            return false;
        temp_path = tmpl;
        const char* script = "#!/bin/sh\nexit 1\n";
        if (write(fd, script, std::strlen(script)) < 0) {
            close(fd);
            unlink(temp_path.c_str());
            return false;
        }
        close(fd);
        chmod(temp_path.c_str(), 0700);
        helper_path = temp_path;
    }
    if (helper_path.empty())
        return false;
    pid_t child = fork();
    if (child < 0) {
        if (!temp_path.empty())
            unlink(temp_path.c_str());
        return false;
    }
    if (child == 0) {
        setpgid(0, 0);
        setenv("SUDO_ASKPASS", helper_path.c_str(), 1);
        int devnull = open("/dev/null", O_RDWR);
        if (devnull >= 0) {
            dup2(devnull, STDIN_FILENO);
            if (devnull > 2)
                close(devnull);
        }
        execl(sudo.c_str(), "sudo", "-A", "-v", static_cast<char*>(nullptr));
        _exit(127);
    }
    bool ok = wait_for_child(child, 120000);
    if (!temp_path.empty())
        unlink(temp_path.c_str());
    return ok;
}

bool pam_has_fprintd() {
    std::vector<std::string> queue = {"/etc/pam.d/sudo"};
    std::vector<std::string> visited;
    for (int depth = 0; depth < 4 && !queue.empty(); ++depth) {
        std::string path = queue.front();
        queue.erase(queue.begin());
        if (std::find(visited.begin(), visited.end(), path) != visited.end())
            continue;
        visited.push_back(path);
        std::ifstream file(path);
        if (!file)
            continue;
        std::string line;
        while (std::getline(file, line)) {
            std::string trimmed = Model::trim_copy(line);
            if (trimmed.empty() || trimmed[0] == '#')
                continue;
            if (trimmed.find("pam_fprintd.so") != std::string::npos)
                return true;
            std::istringstream words(trimmed);
            std::string first, second;
            words >> first >> second;
            if ((first == "include" || first == "@include" || first == "substack" ||
                 first == "include-if") &&
                !second.empty()) {
                std::string included = second[0] == '/' ? second : "/etc/pam.d/" + second;
                queue.push_back(included);
            }
        }
    }
    return false;
}

std::string faillock_warning() {
    int deny = 3;
    std::ifstream conf("/etc/security/faillock.conf");
    if (conf) {
        std::string line;
        while (std::getline(conf, line)) {
            std::string trimmed = Model::trim_copy(line);
            if (trimmed.empty() || trimmed[0] == '#')
                continue;
            auto pos = trimmed.find("deny");
            if (pos != std::string::npos) {
                auto eq = trimmed.find('=');
                if (eq != std::string::npos) {
                    int parsed = std::atoi(Model::trim_copy(trimmed.substr(eq + 1)).c_str());
                    if (parsed > 0)
                        deny = parsed;
                }
            }
        }
    }
    std::string user = std::getenv("USER") ? std::getenv("USER") : "";
    if (user.empty() && std::getenv("LOGNAME"))
        user = std::getenv("LOGNAME");
    if (user.empty())
        return "";
    std::string file;
    for (const char* dir : {"/run/faillock/", "/var/run/faillock/"}) {
        if (access((std::string(dir) + user).c_str(), R_OK) == 0) {
            file = std::string(dir) + user;
            break;
        }
    }
    if (file.empty())
        return "";
    std::ifstream lock(file);
    int failures = 0;
    std::string line;
    while (std::getline(lock, line))
        if (!Model::trim_copy(line).empty())
            ++failures;
    int remaining = deny - failures;
    if (remaining <= 1) {
        int left = std::max(0, remaining);
        return "Warning: faillock locks the account after " + std::to_string(left) +
               (left == 1 ? " more failed attempt." : " more failed attempts.");
    }
    return "";
}

bool authorize_in_terminal() {
    std::string sudo = find_sudo();
    if (sudo.empty())
        return false;
    pid_t child = fork();
    if (child < 0)
        return false;
    if (child == 0) {
        execl(sudo.c_str(), "sudo", "-v", static_cast<char*>(nullptr));
        _exit(127);
    }
    int status = 0;
    while (waitpid(child, &status, 0) < 0 && errno == EINTR) {
    }
    return WIFEXITED(status) && WEXITSTATUS(status) == 0 && sudo_cached();
}

bool authorize_with_askpass() {
    return run_sudo_askpass(find_askpass(), false) && sudo_cached();
}

bool prepare_without_password() {
    if (geteuid() == 0 && find_sudo().empty())
        return true;
    if (geteuid() == 0 || sudo_cached())
        return Sudo::prepare("");
    return false;
}

bool authorize_in_terminal_and_prepare() {
    return authorize_in_terminal() && Sudo::prepare("");
}

bool authorize_with_askpass_and_prepare() {
    return authorize_with_askpass() && Sudo::prepare("");
}
} // namespace Auth
