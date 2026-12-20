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
#include <sys/random.h>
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
string g_token;
string g_socket_path;
string g_trusted_dir;
int g_listen_fd = -1;
thread g_server_thread;
atomic<bool> g_server_stop{false};
mutex g_request_mutex;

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

bool executable_is_trusted(const string& path) {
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

string find_sudo_path() {
    for (const char* candidate : {"/usr/bin/sudo", "/bin/sudo"}) {
        if (executable_is_trusted(candidate))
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
    if (!g_token.empty()) {
        volatile char* p = &g_token[0];
        for (size_t i = 0; i < g_token.size(); ++i)
            p[i] = 0;
    }
    g_token.clear();
}

bool make_token(string& out) {
    unsigned char raw[16];
    ssize_t got = 0;
    while (got < static_cast<ssize_t>(sizeof(raw))) {
        ssize_t n = getrandom(raw + got, sizeof(raw) - static_cast<size_t>(got), 0);
        if (n < 0) {
            if (errno == EINTR)
                continue;
            break;
        }
        got += n;
    }
    if (got != static_cast<ssize_t>(sizeof(raw))) {
        int fd = open("/dev/urandom", O_RDONLY | O_CLOEXEC);
        if (fd < 0)
            return false;
        got = 0;
        while (got < static_cast<ssize_t>(sizeof(raw))) {
            ssize_t n = read(fd, raw + got, sizeof(raw) - static_cast<size_t>(got));
            if (n < 0) {
                if (errno == EINTR)
                    continue;
                close(fd);
                return false;
            }
            if (n == 0) {
                close(fd);
                return false;
            }
            got += n;
        }
        close(fd);
    }
    static const char hex[] = "0123456789abcdef";
    out.clear();
    for (unsigned char b : raw) {
        out.push_back(hex[b >> 4]);
        out.push_back(hex[b & 0x0f]);
    }
    return true;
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

bool sudo_without_password(const string& sudo_path) {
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
        execl(sudo_path.c_str(), "sudo", "-n", "true", static_cast<char*>(nullptr));
        _exit(127);
    }
    int status = 0;
    while (waitpid(child, &status, 0) < 0) {
        if (errno != EINTR)
            return false;
    }
    return WIFEXITED(status) && WEXITSTATUS(status) == 0;
}

int wait_status_to_exit(int status) {
    if (WIFEXITED(status))
        return WEXITSTATUS(status);
    if (WIFSIGNALED(status))
        return 128 + WTERMSIG(status);
    return 1;
}

int run_mediated_command(const vector<string>& args, const int client_fds[3]) {
    string sudo_path = find_sudo_path();
    if (sudo_path.empty())
        return 1;
    bool passwordless = false;
    if (g_password.empty()) {
        passwordless = sudo_without_password(sudo_path);
        if (!passwordless) {
            if (client_fds[2] >= 0) {
                const char msg[] =
                    "  [ERR]   Cached sudo authorization is no longer valid; re-run the installer to re-authorize.\n";
                (void)write_all(client_fds[2], msg, sizeof(msg) - 1);
            }
            return 1;
        }
    } else {
        invalidate_sudo_cache();
        passwordless = sudo_without_password(sudo_path);
    }
    vector<string> prepared_args;
    if (passwordless)
        prepared_args = {"sudo", "-n"};
    else
        prepared_args = {"sudo", "-S", "-k", "-p", ""};
    vector<string> sanitized = sanitize_sudo_args(args);
    prepared_args.insert(prepared_args.end(), sanitized.begin(), sanitized.end());

    vector<char*> argv;
    argv.reserve(prepared_args.size() + 1);
    for (string& a : prepared_args)
        argv.push_back(a.data());
    argv.push_back(nullptr);

    if (passwordless) {
        pid_t child = fork();
        if (child < 0)
            return 1;
        if (child == 0) {
            if (dup2(client_fds[0], STDIN_FILENO) < 0)
                _exit(127);
            if (dup2(client_fds[1], STDOUT_FILENO) < 0)
                _exit(127);
            if (dup2(client_fds[2], STDERR_FILENO) < 0)
                _exit(127);
            for (int fd : {client_fds[0], client_fds[1], client_fds[2]}) {
                if (fd > 2)
                    close(fd);
            }
            execv(sudo_path.c_str(), argv.data());
            _exit(127);
        }
        int status = 0;
        while (waitpid(child, &status, 0) < 0) {
            if (errno != EINTR) {
                status = 1 << 8;
                break;
            }
        }
        if (!g_password.empty())
            invalidate_sudo_cache();
        return wait_status_to_exit(status);
    }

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
    return wait_status_to_exit(status);
}

bool read_fd_to_string(int fd, string& out) {
    char buf[4096];
    while (true) {
        ssize_t n = read(fd, buf, sizeof(buf));
        if (n < 0) {
            if (errno == EINTR)
                continue;
            return false;
        }
        if (n == 0)
            return true;
        out.append(buf, static_cast<size_t>(n));
    }
}

int open_scratch_fd() {
    char tmpl[] = "/tmp/caelestia-root.XXXXXX";
    int fd = mkstemp(tmpl);
    if (fd < 0)
        return -1;
    unlink(tmpl);
    return fd;
}

bool run_root_command(const vector<string>& args, string* out_text) {
    int in_fd = open("/dev/null", O_RDONLY | O_CLOEXEC);
    if (in_fd < 0)
        return false;
    // Scratch files instead of pipes: the child finishes before the output is
    // read, so pipes could fill and deadlock it.
    int out_fd = open_scratch_fd();
    int err_fd = open_scratch_fd();
    if (out_fd < 0 || err_fd < 0) {
        close(in_fd);
        if (out_fd >= 0)
            close(out_fd);
        if (err_fd >= 0)
            close(err_fd);
        return false;
    }
    int fds[3] = {in_fd, out_fd, err_fd};
    int rc = run_mediated_command(args, fds);
    close(in_fd);
    string output;
    string errtext;
    if (lseek(out_fd, 0, SEEK_SET) >= 0)
        read_fd_to_string(out_fd, output);
    if (lseek(err_fd, 0, SEEK_SET) >= 0)
        read_fd_to_string(err_fd, errtext);
    close(out_fd);
    close(err_fd);
    if (out_text)
        *out_text = output;
    return rc == 0;
}

bool prepare_trusted_dir() {
    string exe = self_exe_path();
    if (exe.empty() || g_socket_path.empty() || g_bundle_dir.empty())
        return false;
    const string script = R"SH(
set -euo pipefail
repo="$1"
exe="$2"
socket="$3"
dir="$(mktemp -d /tmp/caelestia-trusted.XXXXXX)"
trap 'rc=$?; if [[ $rc -ne 0 ]]; then rm -rf -- "$dir"; fi' EXIT
chmod 0755 "$dir"
install -m 0755 /dev/null "$dir/sudo"
install -m 0755 /dev/null "$dir/step"
owner="$(stat -c %u -- "$repo")"
group="$(stat -c %g -- "$repo")"
mkdir -p "$dir/installer"
cp -R --preserve=mode --no-preserve=ownership -- "$repo/scripts" "$dir/scripts"
cp -R --preserve=mode --no-preserve=ownership -- "$repo/installer/distro" "$dir/installer/distro"
if [[ -d "$repo/shell/scripts" ]]; then
    mkdir -p "$dir/shell"
    cp -R --preserve=mode --no-preserve=ownership -- "$repo/shell/scripts" "$dir/shell/scripts"
fi
if [[ -d "$repo/src" ]]; then
    mkdir -p "$dir/src"
    for entry in "$repo/src"/* "$repo/src"/.[!.]* "$repo/src"/..?*; do
        [[ -e "$entry" || -L "$entry" ]] || continue
        base="${entry##*/}"
        case "$base" in
            dots|yet-another-monochrome-icon-set) continue ;;
        esac
        cp -R --preserve=mode --no-preserve=ownership -- "$entry" "$dir/src/$base"
    done
    find "$dir/src" -type d -exec chmod 0755 {} +
    find "$dir/src" -type f -exec chmod ug-s,go-w {} +
    [[ -z "$(find "$dir/src" -type l -print -quit 2>/dev/null)" ]] || exit 1
    for base in dots yet-another-monochrome-icon-set; do
        [[ -e "$repo/src/$base" || -L "$repo/src/$base" ]] || continue
        ln -s -- "$repo/src/$base" "$dir/src/$base"
        chown -h -- "$owner:$group" "$dir/src/$base"
    done
    chown -- "root:$group" "$dir/src"
    chmod 1775 "$dir/src"
fi
for entry in "$repo"/* "$repo"/.[!.]* "$repo"/..?*; do
    [[ -e "$entry" || -L "$entry" ]] || continue
    base="${entry##*/}"
    case "$base" in
        scripts|installer|shell|src|backups|sudo|step) continue ;;
    esac
    ln -s -- "$entry" "$dir/$base"
done
if [[ -d "$repo/shell" ]]; then
    for entry in "$repo/shell"/* "$repo/shell"/.[!.]* "$repo/shell"/..?*; do
        [[ -e "$entry" || -L "$entry" ]] || continue
        base="${entry##*/}"
        [[ "$base" == "scripts" ]] && continue
        ln -s -- "$entry" "$dir/shell/$base"
    done
    chown -- "root:$group" "$dir/shell"
    chmod 1775 "$dir/shell"
fi
if [[ ! -d "$repo/backups" ]]; then
    install -d -m 0755 -o "$owner" -g "$group" -- "$repo/backups"
fi
ln -s -- "$repo/backups" "$dir/backups"
find "$dir/scripts" "$dir/installer/distro" -type d -exec chmod 0755 {} +
find "$dir/scripts" "$dir/installer/distro" -type f -exec chmod ug-s,go-w {} +
if [[ -d "$dir/shell/scripts" ]]; then
    find "$dir/shell/scripts" -type d -exec chmod 0755 {} +
    find "$dir/shell/scripts" -type f -exec chmod ug-s,go-w {} +
fi
for tree in "$dir/scripts" "$dir/installer/distro" "$dir/shell/scripts"; do
    [[ -e "$tree" ]] || continue
    [[ -z "$(find "$tree" -type l -print -quit 2>/dev/null)" ]] || exit 1
done
printf '#!/bin/bash\nexec %s --caelestia-sudo-shim %s "$@"\n' "$(printf '%q' "$exe")" "$(printf '%q' "$socket")" > "$dir/sudo"
chmod 0755 "$dir/sudo"
cat > "$dir/step" <<'WRAPPER'
#!/bin/bash
unset CAELESTIA_SUDO_ENTRY_TOKEN CAELESTIA_SUDO_TOKEN
IFS= read -r -u 9 CAELESTIA_SUDO_ENTRY_TOKEN || exit 1
exec 9<&-
unset CAELESTIA_SUDO_TOKEN
export -n CAELESTIA_SUDO_ENTRY_TOKEN 2>/dev/null || true
__caelestia_step_script_7d1f="$1"
shift
source "$__caelestia_step_script_7d1f" "$@"
WRAPPER
chmod 0755 "$dir/step"
printf '%s\n' "$dir"
)SH";
    vector<string> args = {"bash", "-c", script, "caelestia-snapshot", g_bundle_dir, exe,
                           g_socket_path};
    string out;
    if (!run_root_command(args, &out))
        return false;
    while (!out.empty() && (out.back() == '\n' || out.back() == '\r'))
        out.pop_back();
    if (out.empty() || out[0] != '/' || out.find("/tmp/caelestia-trusted.") != 0)
        return false;
    for (char c : out) {
        if (c == '\n' || c == '\r' || c == ' ' || c == '\t')
            return false;
    }
    g_trusted_dir = out;
    return true;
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

string process_exe_path(pid_t pid) {
    char buf[4096];
    string link = "/proc/" + to_string(pid) + "/exe";
    ssize_t len = readlink(link.c_str(), buf, sizeof(buf) - 1);
    if (len <= 0)
        return "";
    buf[len] = '\0';
    return string(buf);
}

string process_exe_name(pid_t pid) {
    string path = process_exe_path(pid);
    if (path.empty())
        return "";
    size_t slash = path.find_last_of('/');
    return slash == string::npos ? path : path.substr(slash + 1);
}

bool process_exe_is_trusted(pid_t pid) {
    string path = process_exe_path(pid);
    return !path.empty() && executable_is_trusted(path);
}

bool token_matches(const string& supplied) {
    if (g_token.empty() || supplied.size() != g_token.size())
        return false;
    unsigned char diff = 0;
    for (size_t i = 0; i < g_token.size(); ++i)
        diff |= static_cast<unsigned char>(g_token[i] ^ supplied[i]);
    return diff == 0;
}

vector<string> process_args(pid_t pid) {
    vector<string> args;
    ifstream file("/proc/" + to_string(pid) + "/cmdline", ios::binary);
    string data((istreambuf_iterator<char>(file)), istreambuf_iterator<char>());
    size_t start = 0;
    while (start < data.size()) {
        size_t end = data.find('\0', start);
        if (end == string::npos)
            end = data.size();
        args.push_back(data.substr(start, end - start));
        start = end + 1;
    }
    return args;
}

bool peer_is_shim(pid_t pid) {
    string exe = self_exe_path();
    if (exe.empty() || process_exe_path(pid) != exe)
        return false;
    vector<string> args = process_args(pid);
    return args.size() >= 3 && args[1] == "--caelestia-sudo-shim" &&
           args[2] == g_socket_path;
}

bool request_is_authorized(pid_t peer_pid, bool token_ok) {
    if (!peer_is_shim(peer_pid))
        return false;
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

    auto is_shell = [](const string& name) {
        return name == "bash" || name == "sh" || name == "dash";
    };
    auto is_step_subshell = [&](pid_t pid) {
        return is_shell(process_exe_name(pid)) && process_cmdline(pid) == process_cmdline(step_pid);
    };
    string base = g_trusted_dir.empty() ? g_bundle_dir : g_trusted_dir;
    while (base.size() > 1 && base.back() == '/')
        base.pop_back();
    auto is_trusted_script_path = [&](const string& script) {
        if (script.empty() || script[0] != '/' || base.empty())
            return false;
        return script.rfind(base + "/scripts/", 0) == 0 ||
               script.rfind(base + "/installer/distro/", 0) == 0;
    };
    auto is_trusted_script_shell = [&](pid_t pid) {
        if (!is_shell(process_exe_name(pid)))
            return false;
        vector<string> args = process_args(pid);
        if (args.size() < 2)
            return false;
        // caelestia_run_trusted_script runs nested scripts through the trusted
        // "step" wrapper, so the script path is the wrapper's argv[2].
        if (args[1] == base + "/step")
            return args.size() >= 3 && is_trusted_script_path(args[2]);
        return is_trusted_script_path(args[1]);
    };
    auto trusted_chain = [&](pid_t start) {
        pid_t chain_cur = start;
        for (int depth = 0; depth < 64; ++depth) {
            pid_t ppid = 0;
            if (!process_parent(chain_cur, ppid) || ppid <= 0)
                return false;
            if (ppid == step_pid)
                return true;
            if (!is_trusted_script_shell(ppid) && !is_step_subshell(ppid))
                return false;
            chain_cur = ppid;
        }
        return false;
    };

    if (token_ok) {
        if (peer_pid != step_pid && trusted_chain(peer_pid))
            return true;
    }

    pid_t parent = 0;
    if (!process_parent(peer_pid, parent) || parent <= 0)
        return false;
    string parent_exe = process_exe_name(parent);
    if ((parent_exe == "yay" || parent_exe == "paru") && process_exe_is_trusted(parent) &&
        trusted_chain(parent)) {
        return true;
    }
    return false;
}

void server_loop() {
    time_t last_keepalive = 0;
    while (!g_server_stop.load()) {
        struct pollfd pfd {};
        pfd.fd = g_listen_fd;
        pfd.events = POLLIN;
        int ready = poll(&pfd, 1, 200);
        if (ready <= 0) {
            if (g_password.empty()) {
                time_t now = time(nullptr);
                if (now - last_keepalive >= 60) {
                    last_keepalive = now;
                    string sudo_path = find_sudo_path();
                    if (!sudo_path.empty()) {
                        pid_t child = fork();
                        if (child == 0) {
                            int devnull = open("/dev/null", O_RDWR);
                            if (devnull >= 0) {
                                dup2(devnull, STDIN_FILENO);
                                dup2(devnull, STDOUT_FILENO);
                                dup2(devnull, STDERR_FILENO);
                                if (devnull > 2)
                                    close(devnull);
                            }
                            execl(sudo_path.c_str(), "sudo", "-n", "true",
                                  static_cast<char*>(nullptr));
                            _exit(127);
                        }
                        if (child > 0) {
                            int status = 0;
                            waitpid(child, &status, 0);
                        }
                    }
                }
            }
            continue;
        }
        if (!(pfd.revents & POLLIN))
            continue;
        int client = accept(g_listen_fd, nullptr, nullptr);
        if (client < 0)
            continue;
        fcntl(client, F_SETFD, FD_CLOEXEC);
        struct ucred cred {};
        socklen_t cred_len = sizeof(cred);
        if (getsockopt(client, SOL_SOCKET, SO_PEERCRED, &cred, &cred_len) != 0 ||
            cred.uid != getuid()) {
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
            args.push_back(std::move(arg));
        }
        uint32_t token_len = 0;
        string supplied_token;
        if (ok) {
            if (!recv_u32(client, token_len) || token_len > 256) {
                ok = false;
            } else if (token_len > 0) {
                supplied_token.assign(token_len, '\0');
                if (!read_all(client, &supplied_token[0], token_len))
                    ok = false;
            }
        }
        if (!ok || !request_is_authorized(cred.pid, token_matches(supplied_token))) {
            close(client);
            continue;
        }
        int client_fds[3] = {-1, -1, -1};
        if (!recv_fds(client, client_fds)) {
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
        int devnull = open("/dev/null", O_RDWR);
        if (devnull >= 0) {
            dup2(devnull, STDIN_FILENO);
            dup2(devnull, STDOUT_FILENO);
            dup2(devnull, STDERR_FILENO);
            if (devnull > 2)
                close(devnull);
        }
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
        setsid();
        int devnull = open("/dev/null", O_RDWR);
        if (devnull >= 0) {
            dup2(devnull, STDIN_FILENO);
            dup2(devnull, STDOUT_FILENO);
            dup2(devnull, STDERR_FILENO);
            if (devnull > 2)
                close(devnull);
        }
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
        int devnull = open("/dev/null", O_RDWR);
        if (devnull >= 0) {
            dup2(devnull, STDIN_FILENO);
            dup2(devnull, STDERR_FILENO);
            if (devnull > 2)
                close(devnull);
        }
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
    string token;
    bool token_read_ok = true;
    struct stat token_fd {};
    // Only the token pipe set up by the step wrapper or caelestia_real_sudo is
    // read here. Processes that call sudo directly (yay, paru) have no token
    // channel; they still connect so the server can authorize their chain.
    if (fstat(9, &token_fd) == 0 && S_ISFIFO(token_fd.st_mode)) {
        for (;;) {
            char buf[256];
            ssize_t n = read(9, buf, sizeof(buf));
            if (n < 0) {
                if (errno == EINTR)
                    continue;
                token_read_ok = false;
                break;
            }
            if (n == 0)
                break;
            if (token.size() + static_cast<size_t>(n) > 256) {
                token_read_ok = false;
                break;
            }
            token.append(buf, static_cast<size_t>(n));
        }
    }
    close(9);
    unsetenv("CAELESTIA_SUDO_TOKEN");
    unsetenv("CAELESTIA_SUDO_ENTRY_TOKEN");
    if (!token_read_ok)
        return 1;
    while (!token.empty() && (token.back() == '\n' || token.back() == '\r'))
        token.pop_back();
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
    if (!send_u32(sock, static_cast<uint32_t>(token.size())) ||
        (token.size() > 0 && !write_all(sock, token.data(), token.size()))) {
        close(sock);
        return 1;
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

string Sudo::step_token() {
    return g_token;
}

string Sudo::trusted_dir() {
    return g_trusted_dir;
}

void remove_trusted_dir() {
    if (g_trusted_dir.empty())
        return;
    run_root_command({"rm", "-rf", "--", g_trusted_dir}, nullptr);
    g_trusted_dir.clear();
}

void Sudo::cleanup() {
    const char* runtime = getenv("XDG_RUNTIME_DIR");
    const char* home = getenv("HOME");
    string state_dir = string(runtime ? runtime : (getenv("XDG_STATE_HOME")
        ? getenv("XDG_STATE_HOME")
        : (home ? string(home) + "/.local/state" : "/tmp"))) + "/caelestia";
    const string pid_file = state_dir + "/inhibit.pid";
    const string cookie_file = state_dir + "/kde_inhibit.cookie";
    ifstream pid_in(pid_file);
    pid_t inhibit_pid = 0;
    pid_in >> inhibit_pid;
    if (inhibit_pid > 0 && inhibit_pid != getpid() && is_systemd_inhibit(inhibit_pid))
        kill(inhibit_pid, SIGKILL);
    release_kde_inhibit(cookie_file);
    unlink(pid_file.c_str());
    unlink(cookie_file.c_str());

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
    remove_trusted_dir();
    unsetenv("CAELESTIA_SUDO_MEDIATED");
    unsetenv("CAELESTIA_SUDO_SHIM");
    unsetenv("CAELESTIA_SUDO_TOKEN");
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

    g_password = password;
    if (!make_token(g_token))
        goto fail;
    if (!prepare_trusted_dir())
        goto fail;
    signal(SIGPIPE, SIG_IGN);
    if (!password.empty())
        invalidate_sudo_cache();
    if (!take_idle_inhibitor())
        goto fail;
    g_server_stop.store(false);
    g_server_thread = thread(server_loop);
    setenv("CAELESTIA_SUDO_MEDIATED", "1", 1);
    setenv("CAELESTIA_SUDO_SHIM", (g_trusted_dir + "/sudo").c_str(), 1);
    unsetenv("CAELESTIA_SUDO_TOKEN");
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
    remove_trusted_dir();
    if (!g_sudo_bin_dir.empty()) {
        std::error_code remove_error;
        std::filesystem::remove_all(g_sudo_bin_dir, remove_error);
        g_sudo_bin_dir.clear();
    }
    wipe_secret();
    return false;
}
