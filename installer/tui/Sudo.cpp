#include "Sudo.hpp"

#include "Globals.hpp"

#include <atomic>
#include <cerrno>
#include <chrono>
#include <csignal>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <mutex>
#include <sstream>
#include <poll.h>
#include <string>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <thread>
#include <unistd.h>
#include <vector>

using namespace std;

namespace {

string g_password;
string g_socket_path;
int g_listen_fd = -1;
thread g_server_thread;
atomic<bool> g_server_stop{false};
mutex g_request_mutex;

bool write_file_excl(const string& path, const string& content, int mode) {
    int fd = open(path.c_str(), O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, mode);
    if (fd == -1) {
        return false;
    }
    ssize_t written = write(fd, content.c_str(), content.size());
    close(fd);
    return written == static_cast<ssize_t>(content.size());
}

string shell_single_quote(const string& value) {
    string quoted = "'";
    for (char c : value) {
        if (c == '\'')
            quoted += "'\\''";
        else
            quoted += c;
    }
    quoted += "'";
    return quoted;
}

bool make_shim_dir(string& out) {
    vector<string> candidates;
    const char* runtime = getenv("XDG_RUNTIME_DIR");
    if (runtime && runtime[0] == '/') {
        struct stat st;
        if (stat(runtime, &st) == 0 && S_ISDIR(st.st_mode) && st.st_uid == getuid()) {
            candidates.push_back(string(runtime) + "/caelestia-bin.XXXXXX");
        }
    }
    candidates.push_back("/tmp/caelestia-bin.XXXXXX");

    for (const string& tmpl : candidates) {
        vector<char> buf(tmpl.begin(), tmpl.end());
        buf.push_back('\0');
        if (char* dir = mkdtemp(buf.data())) {
            out = dir;
            return true;
        }
    }
    return false;
}

string self_exe_path() {
    char buf[4096];
    ssize_t len = readlink("/proc/self/exe", buf, sizeof(buf) - 1);
    if (len <= 0)
        return "";
    buf[len] = '\0';
    return string(buf);
}

string find_sudo_path() {
    for (const char* candidate : {"/usr/bin/sudo", "/bin/sudo"}) {
        if (access(candidate, X_OK) == 0)
            return candidate;
    }
    return "";
}

void wipe_secret() {
    if (!g_password.empty()) {
        volatile char* p = &g_password[0];
        for (size_t i = 0; i < g_password.size(); ++i)
            p[i] = 0;
    }
    g_password.clear();
}

bool write_all(int fd, const void* data, size_t len) {
    const char* ptr = static_cast<const char*>(data);
    while (len > 0) {
        ssize_t n = write(fd, ptr, len);
        if (n < 0) {
            if (errno == EINTR)
                continue;
            return false;
        }
        ptr += n;
        len -= static_cast<size_t>(n);
    }
    return true;
}

bool read_all(int fd, void* data, size_t len) {
    char* ptr = static_cast<char*>(data);
    while (len > 0) {
        ssize_t n = read(fd, ptr, len);
        if (n < 0) {
            if (errno == EINTR)
                continue;
            return false;
        }
        if (n == 0)
            return false;
        ptr += n;
        len -= static_cast<size_t>(n);
    }
    return true;
}

bool send_fds(int sock, const int fds[3]) {
    char marker = 'F';
    struct iovec iov {};
    iov.iov_base = &marker;
    iov.iov_len = 1;
    char cbuf[CMSG_SPACE(sizeof(int) * 3)];
    memset(cbuf, 0, sizeof(cbuf));
    struct msghdr msg {};
    msg.msg_iov = &iov;
    msg.msg_iovlen = 1;
    msg.msg_control = cbuf;
    msg.msg_controllen = sizeof(cbuf);
    struct cmsghdr* cmsg = CMSG_FIRSTHDR(&msg);
    cmsg->cmsg_level = SOL_SOCKET;
    cmsg->cmsg_type = SCM_RIGHTS;
    cmsg->cmsg_len = CMSG_LEN(sizeof(int) * 3);
    memcpy(CMSG_DATA(cmsg), fds, sizeof(int) * 3);
    ssize_t n;
    do {
        n = sendmsg(sock, &msg, 0);
    } while (n < 0 && errno == EINTR);
    return n == 1;
}

bool recv_fds(int sock, int fds[3]) {
    char marker = 0;
    struct iovec iov {};
    iov.iov_base = &marker;
    iov.iov_len = 1;
    char cbuf[CMSG_SPACE(sizeof(int) * 3)];
    memset(cbuf, 0, sizeof(cbuf));
    struct msghdr msg {};
    msg.msg_iov = &iov;
    msg.msg_iovlen = 1;
    msg.msg_control = cbuf;
    msg.msg_controllen = sizeof(cbuf);
    ssize_t n;
    do {
        n = recvmsg(sock, &msg, MSG_CMSG_CLOEXEC);
    } while (n < 0 && errno == EINTR);
    if (n <= 0)
        return false;
    bool have[3] = {false, false, false};
    for (struct cmsghdr* cmsg = CMSG_FIRSTHDR(&msg); cmsg;
         cmsg = CMSG_NXTHDR(&msg, cmsg)) {
        if (cmsg->cmsg_level != SOL_SOCKET || cmsg->cmsg_type != SCM_RIGHTS)
            continue;
        size_t count = (cmsg->cmsg_len - CMSG_LEN(0)) / sizeof(int);
        int received[3] = {-1, -1, -1};
        size_t take = count < 3 ? count : 3;
        memcpy(received, CMSG_DATA(cmsg), take * sizeof(int));
        for (size_t i = 0; i < take; ++i) {
            if (fds[i] < 0) {
                fds[i] = received[i];
                have[i] = true;
            } else {
                close(received[i]);
            }
        }
        for (size_t i = take; i < count; ++i) {
            int extra = -1;
            memcpy(&extra, CMSG_DATA(cmsg) + i * sizeof(int), sizeof(int));
            if (extra >= 0)
                close(extra);
        }
    }
    if (!have[0] || !have[1] || !have[2]) {
        for (int i = 0; i < 3; ++i)
            if (fds[i] >= 0)
                close(fds[i]);
        return false;
    }
    return true;
}

bool send_u32(int fd, uint32_t value) {
    return write_all(fd, &value, sizeof(value));
}

bool recv_u32(int fd, uint32_t& value) {
    return read_all(fd, &value, sizeof(value));
}

void invalidate_sudo_cache() {
    string sudo_path = find_sudo_path();
    if (sudo_path.empty())
        return;
    pid_t child = fork();
    if (child < 0)
        return;
    if (child == 0) {
        int devnull = open("/dev/null", O_RDWR);
        if (devnull >= 0) {
            dup2(devnull, STDIN_FILENO);
            dup2(devnull, STDOUT_FILENO);
            dup2(devnull, STDERR_FILENO);
            if (devnull > 2)
                close(devnull);
        }
        execl(sudo_path.c_str(), "sudo", "-k", static_cast<char*>(nullptr));
        _exit(127);
    }
    int status = 0;
    while (waitpid(child, &status, 0) < 0 && errno == EINTR) {
    }
}

vector<string> sanitize_sudo_args(const vector<string>& args) {
    vector<string> out;
    for (size_t i = 0; i < args.size(); ++i) {
        const string& a = args[i];
        if (a == "--") {
            out.push_back(a);
            for (++i; i < args.size(); ++i)
                out.push_back(args[i]);
            break;
        }
        if (!a.empty() && a[0] == '-') {
            if (a == "-n" || a == "--non-interactive" || a == "-A" || a == "--askpass" ||
                a == "-S" || a == "--stdin" || a == "-k" || a == "--reset-timestamp") {
                continue;
            }
            out.push_back(a);
            if (a == "-u" || a == "-g" || a == "-U" || a == "-C" || a == "-D" || a == "-R" ||
                a == "-T" || a == "-h" || a == "-p" || a == "-r" || a == "-t" ||
                a == "--user" || a == "--group" || a == "--other-user" || a == "--close-from" ||
                a == "--chdir" || a == "--chroot" || a == "--command-timeout" || a == "--host" ||
                a == "--prompt" || a == "--role" || a == "--type") {
                if (i + 1 < args.size())
                    out.push_back(args[++i]);
            }
            continue;
        }
        out.push_back(a);
        for (++i; i < args.size(); ++i)
            out.push_back(args[i]);
        break;
    }
    return out;
}

int run_mediated_command(const vector<string>& args, const int client_fds[3]) {
    string sudo_path = find_sudo_path();
    if (sudo_path.empty())
        return 1;
    vector<string> prepared_args = {"sudo", "-S", "-k", "-p", ""};
    vector<string> sanitized = sanitize_sudo_args(args);
    prepared_args.insert(prepared_args.end(), sanitized.begin(), sanitized.end());

    vector<char*> argv;
    argv.reserve(prepared_args.size() + 1);
    for (string& a : prepared_args)
        argv.push_back(a.data());
    argv.push_back(nullptr);

    int pw_pipe[2];
    if (pipe(pw_pipe) != 0)
        return 1;

    pid_t child = fork();
    if (child < 0) {
        close(pw_pipe[0]);
        close(pw_pipe[1]);
        return 1;
    }
    if (child == 0) {
        close(pw_pipe[1]);
        if (dup2(pw_pipe[0], STDIN_FILENO) < 0)
            _exit(127);
        if (dup2(client_fds[1], STDOUT_FILENO) < 0)
            _exit(127);
        if (dup2(client_fds[2], STDERR_FILENO) < 0)
            _exit(127);
        for (int fd : {pw_pipe[0], client_fds[0], client_fds[1], client_fds[2]}) {
            if (fd > 2)
                close(fd);
        }
        execv(sudo_path.c_str(), argv.data());
        _exit(127);
    }

    string line = g_password + "\n";
    if (!write_all(pw_pipe[1], line.data(), line.size())) {
        line.assign(line.size(), '\0');
    }

    int status = 0;
    bool reaped = false;
    auto deadline = chrono::steady_clock::now() + chrono::seconds(10);
    while (chrono::steady_clock::now() < deadline) {
        pid_t done = waitpid(child, &status, WNOHANG);
        if (done == child) {
            reaped = true;
            break;
        }
        int available = 0;
        if (ioctl(pw_pipe[0], FIONREAD, &available) == 0 && available == 0)
            break;
        this_thread::sleep_for(chrono::milliseconds(1));
    }

    struct stat st {};
    if (fstat(client_fds[0], &st) == 0 && (S_ISFIFO(st.st_mode) || S_ISREG(st.st_mode))) {
        char buf[16384];
        for (;;) {
            ssize_t n = read(client_fds[0], buf, sizeof(buf));
            if (n < 0) {
                if (errno == EINTR)
                    continue;
                break;
            }
            if (n == 0)
                break;
            if (!write_all(pw_pipe[1], buf, static_cast<size_t>(n)))
                break;
        }
    }

    close(pw_pipe[1]);
    close(pw_pipe[0]);

    if (!reaped) {
        status = 1 << 8;
        while (waitpid(child, &status, 0) < 0) {
            if (errno != EINTR)
                break;
        }
    }
    invalidate_sudo_cache();
    if (WIFEXITED(status))
        return WEXITSTATUS(status);
    if (WIFSIGNALED(status))
        return 128 + WTERMSIG(status);
    return 1;
}

void close_fds(int fds[3]) {
    for (int i = 0; i < 3; ++i) {
        if (fds[i] >= 0) {
            close(fds[i]);
            fds[i] = -1;
        }
    }
}

bool process_parent(pid_t pid, pid_t& ppid) {
    ifstream stat_file("/proc/" + to_string(pid) + "/stat");
    string line;
    if (!getline(stat_file, line))
        return false;
    size_t close_paren = line.rfind(')');
    if (close_paren == string::npos)
        return false;
    istringstream rest(line.substr(close_paren + 1));
    char state = 0;
    long parent = 0;
    if (!(rest >> state >> parent) || parent < 0)
        return false;
    ppid = static_cast<pid_t>(parent);
    return true;
}

string process_cmdline(pid_t pid) {
    ifstream cmdline("/proc/" + to_string(pid) + "/cmdline", ios::binary);
    string data((istreambuf_iterator<char>(cmdline)), istreambuf_iterator<char>());
    return data;
}

string process_exe_name(pid_t pid) {
    char buf[4096];
    string link = "/proc/" + to_string(pid) + "/exe";
    ssize_t len = readlink(link.c_str(), buf, sizeof(buf) - 1);
    if (len <= 0)
        return "";
    buf[len] = '\0';
    string path(buf);
    size_t slash = path.find_last_of('/');
    return slash == string::npos ? path : path.substr(slash + 1);
}

bool request_is_authorized(pid_t peer_pid) {
    pid_t step_pid = 0;
    pid_t cur = peer_pid;
    for (int depth = 0; depth < 64; ++depth) {
        pid_t ppid = 0;
        if (!process_parent(cur, ppid) || ppid <= 0)
            return false;
        if (ppid == getpid()) {
            step_pid = cur;
            break;
        }
        cur = ppid;
    }
    if (step_pid <= 0)
        return false;
    string step_exe = process_exe_name(step_pid);
    if (step_exe != "bash" && step_exe != "sh" && step_exe != "dash")
        return false;

    pid_t parent = 0;
    if (!process_parent(peer_pid, parent) || parent <= 0)
        return false;
    if (parent == step_pid)
        return true;
    pid_t grandparent = 0;
    if (!process_parent(parent, grandparent) || grandparent != step_pid)
        return false;
    string parent_exe = process_exe_name(parent);
    if (parent_exe == "yay" || parent_exe == "paru")
        return true;
    if ((parent_exe == "bash" || parent_exe == "sh" || parent_exe == "dash") &&
        process_cmdline(parent) == process_cmdline(step_pid)) {
        return true;
    }
    return false;
}

void server_loop() {
    while (!g_server_stop.load()) {
        struct pollfd pfd {};
        pfd.fd = g_listen_fd;
        pfd.events = POLLIN;
        int ready = poll(&pfd, 1, 200);
        if (ready <= 0)
            continue;
        if (!(pfd.revents & POLLIN))
            continue;
        int client = accept(g_listen_fd, nullptr, nullptr);
        if (client < 0)
            continue;
        fcntl(client, F_SETFD, FD_CLOEXEC);
        struct ucred cred {};
        socklen_t cred_len = sizeof(cred);
        if (getsockopt(client, SOL_SOCKET, SO_PEERCRED, &cred, &cred_len) != 0 ||
            cred.uid != getuid() || !request_is_authorized(cred.pid)) {
            close(client);
            continue;
        }
        uint32_t argc = 0;
        if (!recv_u32(client, argc) || argc > 4096) {
            close(client);
            continue;
        }
        vector<string> args;
        args.reserve(argc);
        bool ok = true;
        for (uint32_t i = 0; i < argc; ++i) {
            uint32_t len = 0;
            if (!recv_u32(client, len) || len > 1024 * 1024) {
                ok = false;
                break;
            }
            string arg(len, '\0');
            if (len > 0 && !read_all(client, &arg[0], len)) {
                ok = false;
                break;
            }
            args.push_back(move(arg));
        }
        int client_fds[3] = {-1, -1, -1};
        if (!ok || !recv_fds(client, client_fds)) {
            close_fds(client_fds);
            close(client);
            continue;
        }
        int code = 1;
        {
            lock_guard<mutex> lock(g_request_mutex);
            code = run_mediated_command(args, client_fds);
        }
        close_fds(client_fds);
        int32_t status = code;
        write_all(client, &status, sizeof(status));
        close(client);
    }
}

bool is_systemd_inhibit(pid_t pid) {
    ifstream cmdline("/proc/" + to_string(pid) + "/cmdline", ios::binary);
    string command((istreambuf_iterator<char>(cmdline)), istreambuf_iterator<char>());
    return command.find("systemd-inhibit") != string::npos;
}

void release_kde_inhibit(const string& cookie_file) {
    ifstream cookie(cookie_file);
    string value;
    getline(cookie, value);
    if (value.empty())
        return;
    pid_t child = fork();
    if (child == 0) {
        execlp("qdbus6", "qdbus6", "org.freedesktop.ScreenSaver",
               "/ScreenSaver", "org.freedesktop.ScreenSaver.UnInhibit",
               value.c_str(), static_cast<char*>(nullptr));
        _exit(127);
    }
    if (child > 0)
        waitpid(child, nullptr, 0);
}

bool take_idle_inhibitor() {
    const char* runtime = getenv("XDG_RUNTIME_DIR");
    const char* home = getenv("HOME");
    string state_dir = string(runtime ? runtime : (getenv("XDG_STATE_HOME")
        ? getenv("XDG_STATE_HOME")
        : (home ? string(home) + "/.local/state" : "/tmp"))) + "/caelestia";
    std::error_code state_error;
    std::filesystem::create_directories(state_dir, state_error);
    if (state_error || chmod(state_dir.c_str(), 0700) != 0) {
        return false;
    }
    const string pid_file = state_dir + "/inhibit.pid";
    const string cookie_file = state_dir + "/kde_inhibit.cookie";

    ifstream old_pid(pid_file);
    pid_t pid = 0;
    old_pid >> pid;
    if (pid > 0 && pid != getpid() && pid != getppid() && is_systemd_inhibit(pid))
        kill(pid, SIGKILL);
    release_kde_inhibit(cookie_file);

    pid = fork();
    if (pid == 0) {
        execlp("systemd-inhibit", "systemd-inhibit", "--what=idle:sleep",
               "--who=Caelestia installer", "--why=Installation in progress",
               "bash", "-c", "while :; do sleep 600; done",
               static_cast<char*>(nullptr));
        _exit(127);
    }
    if (pid > 0) {
        ofstream pid_out(pid_file);
        pid_out << pid << '\n';
    }

    int cookie_fd = open(cookie_file.c_str(), O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0600);
    pid = fork();
    if (pid == 0) {
        if (cookie_fd >= 0)
            dup2(cookie_fd, STDOUT_FILENO);
        execlp("qdbus6", "qdbus6", "org.freedesktop.ScreenSaver",
               "/ScreenSaver", "org.freedesktop.ScreenSaver.Inhibit",
               "Caelestia installer", "Installation in progress",
               static_cast<char*>(nullptr));
        _exit(127);
    }
    if (cookie_fd >= 0)
        close(cookie_fd);
    if (pid > 0)
        waitpid(pid, nullptr, 0);
    return true;
}

}

int Sudo::shim_main(const char* socket_path, int argc, char** argv) {
    int sock = socket(AF_UNIX, SOCK_STREAM, 0);
    if (sock < 0)
        return 1;
    struct sockaddr_un addr {};
    addr.sun_family = AF_UNIX;
    if (!socket_path || strlen(socket_path) >= sizeof(addr.sun_path)) {
        close(sock);
        return 1;
    }
    strncpy(addr.sun_path, socket_path, sizeof(addr.sun_path) - 1);
    if (connect(sock, reinterpret_cast<struct sockaddr*>(&addr), sizeof(addr)) != 0) {
        close(sock);
        return 1;
    }
    if (!send_u32(sock, static_cast<uint32_t>(argc < 0 ? 0 : argc))) {
        close(sock);
        return 1;
    }
    for (int i = 0; i < argc; ++i) {
        string arg = argv[i] ? argv[i] : "";
        if (!send_u32(sock, static_cast<uint32_t>(arg.size())) ||
            (arg.size() > 0 && !write_all(sock, arg.data(), arg.size()))) {
            close(sock);
            return 1;
        }
    }
    int fds[3] = {STDIN_FILENO, STDOUT_FILENO, STDERR_FILENO};
    if (!send_fds(sock, fds)) {
        close(sock);
        return 1;
    }
    int32_t status = 1;
    if (!read_all(sock, &status, sizeof(status))) {
        close(sock);
        return 1;
    }
    close(sock);
    return status;
}

void Sudo::cleanup() {
    g_server_stop.store(true);
    if (g_server_thread.joinable())
        g_server_thread.join();
    if (g_listen_fd >= 0) {
        close(g_listen_fd);
        g_listen_fd = -1;
    }
    if (!g_socket_path.empty()) {
        unlink(g_socket_path.c_str());
        g_socket_path.clear();
    }
    unsetenv("CAELESTIA_SUDO_MEDIATED");
    unsetenv("CAELESTIA_SUDO_SHIM");
    if (!g_sudo_bin_dir.empty()) {
        std::error_code remove_error;
        std::filesystem::remove_all(g_sudo_bin_dir, remove_error);
        if (remove_error) {
            cerr << "[installer] warning: could not remove the sudo shim directory "
                 << g_sudo_bin_dir << endl;
        }
        g_sudo_bin_dir.clear();
    }
    wipe_secret();
}

bool Sudo::prepare(const string& password) {
    if (!g_sudo_bin_dir.empty())
        Sudo::cleanup();
    string dir;
    if (!make_shim_dir(dir))
        return false;
    g_sudo_bin_dir = dir;
    g_socket_path = dir + "/sudo.sock";
    struct sockaddr_un addr {};
    if (g_socket_path.size() >= sizeof(addr.sun_path))
        goto fail;
    addr.sun_family = AF_UNIX;
    strncpy(addr.sun_path, g_socket_path.c_str(), sizeof(addr.sun_path) - 1);
    g_listen_fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (g_listen_fd < 0)
        goto fail;
    if (bind(g_listen_fd, reinterpret_cast<struct sockaddr*>(&addr), sizeof(addr)) != 0)
        goto fail;
    chmod(g_socket_path.c_str(), 0600);
    if (listen(g_listen_fd, 8) != 0)
        goto fail;

    {
        string exe = self_exe_path();
        if (exe.empty())
            goto fail;
        string wrapper = "#!/bin/bash\nexec " + shell_single_quote(exe) +
                         " --caelestia-sudo-shim " + shell_single_quote(g_socket_path) +
                         " \"$@\"\n";
        if (!write_file_excl(g_sudo_bin_dir + "/sudo", wrapper, 0700))
            goto fail;
    }

    g_password = password;
    signal(SIGPIPE, SIG_IGN);
    invalidate_sudo_cache();
    if (!take_idle_inhibitor())
        goto fail;
    g_server_stop.store(false);
    g_server_thread = thread(server_loop);
    setenv("CAELESTIA_SUDO_MEDIATED", "1", 1);
    setenv("CAELESTIA_SUDO_SHIM", (g_sudo_bin_dir + "/sudo").c_str(), 1);
    unsetenv("SUDO_ASKPASS");
    return true;

fail:
    if (g_listen_fd >= 0) {
        close(g_listen_fd);
        g_listen_fd = -1;
    }
    if (!g_socket_path.empty()) {
        unlink(g_socket_path.c_str());
        g_socket_path.clear();
    }
    if (!g_sudo_bin_dir.empty()) {
        std::error_code remove_error;
        std::filesystem::remove_all(g_sudo_bin_dir, remove_error);
        g_sudo_bin_dir.clear();
    }
    wipe_secret();
    return false;
}
