#include "Runner.hpp"
#include "Globals.hpp"
#include "Input.hpp"
#include "Sudo.hpp"
#include "Term.hpp"
#include "UI.hpp"
#include "json.hpp"

#include <algorithm>
#include <cerrno>
#include <chrono>
#include <csignal>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <sstream>
#include <sys/stat.h>
#include <sys/wait.h>
#include <thread>
#include <unistd.h>

extern volatile sig_atomic_t g_sigint_received;
extern volatile sig_atomic_t g_sigterm_received;

namespace fs = std::filesystem;

namespace {
using Clock = std::chrono::steady_clock;

long long epoch_seconds() {
    return static_cast<long long>(std::time(nullptr));
}

void emit_json(const nlohmann::json& value) {
    std::cout << value.dump() << "\n" << std::flush;
}

void emit_plain(const std::string& line) {
    std::cout << line << "\n" << std::flush;
}

void debug_log(const std::string& line) {
    if (g_debug)
        std::cerr << "[installer] " << line << std::endl;
}

bool write_all(int fd, const char* data, size_t length) {
    size_t offset = 0;
    while (offset < length) {
        ssize_t n = write(fd, data + offset, length - offset);
        if (n < 0 && errno == EINTR)
            continue;
        if (n <= 0)
            return false;
        offset += static_cast<size_t>(n);
    }
    return true;
}

int demo_delay_ms(const Model::Step& step) {
    if (step.id == "update" || step.id == "uninstall")
        return 1800;
    return 900;
}

int demo_step_delay(const Model::Step& step) {
    int delay = demo_delay_ms(step);
    if (const char* value = std::getenv("CAELESTIA_DEMO_STEP_DELAY_MS")) {
        int parsed = std::atoi(value);
        if (parsed >= 0)
            delay = parsed;
    }
    return delay;
}

bool demo_matches(const char* env_name, const Model::Step& step) {
    const char* value = std::getenv(env_name);
    if (!value || !*value)
        return false;
    return step.id == value || step.script_path == value || step.name == value;
}

[[noreturn]] void run_demo_step(const Model::Step& step) {
    if (step.id == "update") {
        dprintf(STDOUT_FILENO,
                "  [INFO]  Demo mode: would update Caelestia from the bundle, but changes nothing.\n");
    } else if (step.id == "uninstall") {
        dprintf(STDOUT_FILENO,
                "  [INFO]  Demo mode: would remove Caelestia and restore backups, but changes nothing.\n");
    } else {
        dprintf(STDOUT_FILENO, "  [INFO]  Demo mode: would run %s, but changes nothing.\n",
                step.script_path.c_str());
    }
    int delay = demo_step_delay(step);
    int slept = 0;
    while (slept < delay) {
        int chunk = std::min(100, delay - slept);
        usleep(static_cast<useconds_t>(chunk) * 1000);
        slept += chunk;
    }
    if (demo_matches("CAELESTIA_DEMO_FAIL_STEP", step)) {
        dprintf(STDOUT_FILENO, "  [ERR]   Demo mode: simulated failure in %s.\n", step.name.c_str());
        _exit(1);
    }
    if (demo_matches("CAELESTIA_DEMO_WARN_STEP", step))
        dprintf(STDOUT_FILENO, "  [WARN]  Demo mode: simulated warning in %s.\n", step.name.c_str());
    dprintf(STDOUT_FILENO, "  [OK]    Demo mode: simulated %s.\n", step.name.c_str());
    _exit(0);
}

pid_t spawn_step(const Model::Step& step, const std::string& script_path, int log_fd, bool demo) {
    pid_t child = fork();
    if (child < 0)
        return -1;
    if (child == 0) {
        setpgid(0, 0);
        if (log_fd >= 0) {
            dup2(log_fd, STDOUT_FILENO);
            dup2(log_fd, STDERR_FILENO);
        }
        int devnull = open("/dev/null", O_RDONLY);
        if (devnull >= 0) {
            dup2(devnull, STDIN_FILENO);
            if (devnull > 2)
                close(devnull);
        }
        unsetenv("CAELESTIA_SUDO_TOKEN");
        unsetenv("CAELESTIA_SUDO_ENTRY_TOKEN");
        if (demo)
            run_demo_step(step);
        std::string trusted = Sudo::trusted_dir();
        std::string shim_dir = trusted.empty() ? g_sudo_bin_dir : trusted;
        if (!shim_dir.empty()) {
            std::string token = Sudo::step_token();
            int token_pipe[2] = {-1, -1};
            if (token.empty() || pipe(token_pipe) != 0)
                _exit(127);
            std::string payload = token + "\n";
            if (!write_all(token_pipe[1], payload.data(), payload.size()))
                _exit(127);
            close(token_pipe[1]);
            if (token_pipe[0] != 9) {
                if (dup2(token_pipe[0], 9) < 0)
                    _exit(127);
                close(token_pipe[0]);
            }
            int flags = fcntl(9, F_GETFD, 0);
            if (flags < 0 || fcntl(9, F_SETFD, flags & ~FD_CLOEXEC) < 0)
                _exit(127);
            std::string wrapper = shim_dir + "/step";
            execl("/usr/bin/stdbuf", "stdbuf", "-oL", "-eL", wrapper.c_str(),
                  script_path.c_str(), static_cast<char*>(nullptr));
            execl(wrapper.c_str(), wrapper.c_str(), script_path.c_str(),
                  static_cast<char*>(nullptr));
        }
        execlp("stdbuf", "stdbuf", "-oL", "-eL", "bash", script_path.c_str(),
               static_cast<char*>(nullptr));
        execlp("bash", "bash", script_path.c_str(), static_cast<char*>(nullptr));
        _exit(127);
    }
    return child;
}

bool read_log_delta(const std::string& path, long long offset, std::string& out) {
    std::ifstream file(path, std::ios::binary);
    if (!file)
        return false;
    file.seekg(0, std::ios::end);
    long long end = file.tellg();
    if (end <= offset)
        return false;
    file.seekg(offset, std::ios::beg);
    std::string data(static_cast<size_t>(end - offset), '\0');
    file.read(&data[0], static_cast<std::streamsize>(data.size()));
    data.resize(static_cast<size_t>(file.gcount()));
    out = std::move(data);
    return true;
}

std::string last_log_line(const std::string& path) {
    auto lines = UI::read_log_tail(path, 8);
    for (auto it = lines.rbegin(); it != lines.rend(); ++it) {
        std::string trimmed = Model::trim_copy(*it);
        if (!trimmed.empty())
            return trimmed;
    }
    return "";
}

void kill_step(pid_t child) {
    if (child <= 0)
        return;
    kill(-child, SIGTERM);
    kill(child, SIGTERM);
    auto start = Clock::now();
    while (true) {
        int status = 0;
        pid_t r = waitpid(child, &status, WNOHANG);
        if (r == child)
            return;
        auto elapsed = std::chrono::duration_cast<std::chrono::milliseconds>(Clock::now() - start).count();
        if (elapsed > 4000) {
            kill(-child, SIGKILL);
            kill(child, SIGKILL);
            waitpid(child, &status, 0);
            return;
        }
        usleep(30000);
    }
}

std::string read_backup_dir(const std::string& cache_dir) {
    std::ifstream file(cache_dir + "/backup-dir.txt");
    std::string path;
    if (file >> path)
        return path;
    return "";
}

bool ensure_private_dir(const std::string& path, std::string& error) {
    std::error_code ec;
    fs::create_directories(path, ec);
    if (ec) {
        error = "The installer could not create " + path + ": " + ec.message();
        return false;
    }
    struct stat st {};
    if (lstat(path.c_str(), &st) != 0 || !S_ISDIR(st.st_mode) || st.st_uid != getuid()) {
        error = "The installer will not use a directory owned by another user: " + path;
        return false;
    }
    if (chmod(path.c_str(), 0700) != 0) {
        error = "The installer could not restrict permissions on " + path + ": " + strerror(errno);
        return false;
    }
    return true;
}

void update_latest_log(const std::string& log_path, const std::string& latest) {
    std::error_code ec;
    fs::remove(latest, ec);
    fs::create_symlink(log_path, latest, ec);
    if (ec) {
        fs::copy_file(log_path, latest, fs::copy_options::overwrite_existing, ec);
    }
}

void configure_step_environment(const std::string& cache_dir, const std::string& step_root,
                                const std::string& run_id, const std::string& log_path,
                                const std::string& base_distro) {
    setenv("CACHE_DIR", cache_dir.c_str(), 1);
    setenv("BUILDDIR", (cache_dir + "/makepkg-build").c_str(), 1);
    setenv("PKGDEST", (cache_dir + "/makepkg-packages").c_str(), 1);
    setenv("SRCDEST", (cache_dir + "/makepkg-sources").c_str(), 1);
    setenv("SRCPKGDEST", (cache_dir + "/makepkg-srcpackages").c_str(), 1);
    setenv("BASE_DISTRO", base_distro.c_str(), 1);
    setenv("BUNDLE_DIR", step_root.c_str(), 1);
    setenv("GIT_CONFIG_COUNT", "1", 1);
    setenv("GIT_CONFIG_KEY_0", "safe.directory", 1);
    setenv("GIT_CONFIG_VALUE_0", step_root.c_str(), 1);
    setenv("CONFIRM_ARG", "--noconfirm", 1);
    setenv("CAELESTIA_FRESH_INSTALL", "1", 1);
    setenv("CAELESTIA_RUN_ID", run_id.c_str(), 1);
    setenv("CAELESTIA_LOG_FILE", log_path.c_str(), 1);
    setenv("CAELESTIA_NONINTERACTIVE", "1", 1);
    setenv("CAELESTIA_SETUP_RUNNING", "1", 1);
    if (!g_bundle_dir.empty())
        setenv("CAELESTIA_SOURCE_DIR", g_bundle_dir.c_str(), 1);
    std::string shim_dir = Sudo::trusted_dir();
    if (shim_dir.empty())
        shim_dir = g_sudo_bin_dir;
    if (!shim_dir.empty()) {
        std::string system_path =
            "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin";
        setenv("PATH", (shim_dir + ":" + system_path).c_str(), 1);
    }
}

bool is_final_status(const std::string& status) {
    return status == "OK" || status == "WARN" || status == "SKIPPED" || status == "IGNORED";
}

int signal_exit_code() {
    if (g_sigterm_received)
        return 128 + static_cast<int>(g_sigterm_received);
    if (g_sigint_received)
        return 128 + static_cast<int>(g_sigint_received);
    return 130;
}
} // namespace

namespace Runner {
Model::RunResult execute(AppContext& app, const Model::Plan& plan, const RunOptions& options) {
    Model::RunResult result;
    result.run_id = options.run_id;
    auto run_start = Clock::now();
    Model::StorePaths paths = Model::store_paths();
    std::string error;
    for (const std::string& dir : {paths.cache_dir,
                                   paths.cache_dir + "/makepkg-build",
                                   paths.cache_dir + "/makepkg-packages",
                                   paths.cache_dir + "/makepkg-sources",
                                   paths.cache_dir + "/makepkg-srcpackages",
                                   paths.logs_dir}) {
        if (!ensure_private_dir(dir, error)) {
            std::cerr << "[installer] " << error << std::endl;
            result.exit_code = Model::ExitCode::Runtime;
            result.failure_summary = error;
            return result;
        }
    }
    std::error_code ec;
    fs::remove(paths.cache_dir + "/failed_steps.txt", ec);
    fs::remove(paths.cache_dir + "/failed_packages.txt", ec);

    std::string log_path = options.log_path;
    if (log_path.empty())
        log_path = paths.logs_dir + "/" + options.run_id + ".log";
    std::string step_root = options.demo ? std::string() : Sudo::trusted_dir();
    if (step_root.empty())
        step_root = options.bundle_dir;
    configure_step_environment(paths.cache_dir, step_root, options.run_id, log_path,
                               app.facts.base_distro);

    Model::Progress progress;
    progress.run_id = options.run_id;
    progress.plan_hash = options.plan_hash;
    progress.log_path = log_path;
    progress.action = "install";
    progress.answers = options.answers;

    bool resumed = false;
    if (options.resume && !options.no_resume) {
        if (Model::load_progress(paths.progress_file, progress, error) &&
            progress.action == "install" && progress.plan_hash == options.plan_hash &&
            !progress.complete) {
            resumed = true;
            progress.run_id = options.run_id;
            progress.log_path = log_path;
            progress.answers = options.answers;
        } else {
            progress = Model::Progress();
            progress.run_id = options.run_id;
            progress.plan_hash = options.plan_hash;
            progress.log_path = log_path;
            progress.action = "install";
            progress.answers = options.answers;
        }
    }
    if (!resumed && !options.no_resume)
        Model::remove_progress(paths.progress_file);

    int log_flags = O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC | O_NOFOLLOW;
    if (!resumed)
        log_flags |= O_TRUNC;
    int log_fd = open(log_path.c_str(), log_flags, 0600);
    if (log_fd < 0) {
        result.exit_code = Model::ExitCode::Runtime;
        result.failure_summary =
            "The installer could not open the log at " + log_path + ": " + strerror(errno);
        std::cerr << "[installer] " << result.failure_summary << std::endl;
        return result;
    }
    update_latest_log(log_path, paths.latest_log);

    std::vector<Model::Step> steps;
    for (const auto& item : plan.items) {
        Model::Step step = item.step;
        if (!item.included)
            step.status = "SKIPPED";
        steps.push_back(step);
    }
    if (resumed) {
        for (auto& step : steps) {
            auto it = progress.steps.find(step.id);
            if (it != progress.steps.end()) {
                if (is_final_status(it->second.status))
                    step.status = it->second.status;
                else
                    step.status = "PENDING";
            }
        }
    }
    for (auto& step : steps) {
        if (!progress.steps.count(step.id))
            progress.steps[step.id] = {step.status, 0, 0};
    }
    Model::save_progress(paths.progress_file, progress, error);

    Model::Timings timings;
    Model::load_timings(paths.timings_file, timings);

    auto save_progress_now = [&]() {
        std::string save_error;
        if (!Model::save_progress(paths.progress_file, progress, save_error))
            debug_log("could not save progress: " + save_error);
    };

    auto emit_step_event = [&](const Model::Step& step, const std::string& phase) {
        if (options.json) {
            nlohmann::json event;
            event["event"] = "step";
            event["phase"] = phase;
            event["id"] = step.id;
            event["name"] = step.name;
            event["status"] = step.status;
            event["duration_ms"] = step.duration_ms;
            emit_json(event);
        } else if (options.plain) {
            emit_plain("[" + step.status + "] " + step.name);
        }
    };

    bool pending_cancel = false;
    bool had_failure_skip = false;
    size_t spinner = 0;
    std::string detail;
    bool abort_signal = false;
    int signal_exit = 0;

    for (size_t i = 0; i < steps.size(); ++i) {
        Model::Step& step = steps[i];
        if (is_final_status(step.status)) {
            if (step.status == "SKIPPED" && !progress.steps[step.id].status.empty())
                step.status = progress.steps[step.id].status;
            emit_step_event(step, "resume");
            continue;
        }
        if (step.status != "PENDING")
            step.status = "PENDING";

        bool stop_all = false;
        bool retry_step = true;
        while (retry_step) {
            retry_step = false;
            if (g_quit || g_sigint_received || g_sigterm_received) {
                abort_signal = true;
                signal_exit = signal_exit_code();
                stop_all = true;
                break;
            }
        step.status = "RUNNING";
        step.duration_ms = 0;
        progress.steps[step.id] = {"RUNNING", epoch_seconds(), 0};
        save_progress_now();
        debug_log("step start: " + step.name);
        emit_step_event(step, "start");
        if (options.plain)
            emit_plain("=> " + step.name);

        long long start_offset = 0;
        {
            struct stat st {};
            if (fstat(log_fd, &st) == 0)
                start_offset = st.st_size;
        }
        dprintf(log_fd, "\n[CAELESTIA] %s\n", step.name.c_str());

        std::string script = step_root + "/" + step.script_path;
        pid_t child = spawn_step(step, script, log_fd, options.demo);
        if (child < 0) {
            step.status = "FAILED";
            step.duration_ms = 0;
            emit_step_event(step, "finish");
            result.failed_steps.push_back(step.name);
            result.exit_code = Model::ExitCode::Runtime;
            result.failure_summary = "The installer could not start " + step.name + ".";
            stop_all = true;
            break;
        }

        auto step_start = Clock::now();
        int child_status = 0;
        bool child_done = false;
        while (!child_done) {
            pid_t r = waitpid(child, &child_status, WNOHANG);
            if (r == child) {
                child_done = true;
                break;
            }
            if (r < 0 && errno != EINTR) {
                child_status = 127 << 8;
                child_done = true;
                break;
            }
            if (g_quit || g_sigint_received || g_sigterm_received) {
                kill_step(child);
                abort_signal = true;
                signal_exit = signal_exit_code();
                progress.steps[step.id] = {"PENDING", epoch_seconds(), epoch_seconds()};
                save_progress_now();
                break;
            }
            if (!options.interactive) {
                usleep(100000);
                continue;
            }
            detail = last_log_line(log_path);
            double elapsed = std::chrono::duration<double>(Clock::now() - run_start).count();
            double remaining = 0;
            for (size_t j = i + 1; j < steps.size(); ++j) {
                if (!is_final_status(steps[j].status)) {
                    auto it = timings.seconds.find(steps[j].id);
                    if (it != timings.seconds.end())
                        remaining += it->second;
                }
            }
            auto it_cur = timings.seconds.find(step.id);
            if (it_cur != timings.seconds.end())
                remaining += std::max(0.0, it_cur->second -
                                               std::chrono::duration<double>(Clock::now() - step_start).count());
            RunSnapshot snapshot;
            snapshot.plan = &plan;
            snapshot.steps = steps;
            snapshot.current_index = i;
            snapshot.elapsed_seconds = elapsed;
            snapshot.estimate_seconds = elapsed + remaining;
            snapshot.detail = detail;
            snapshot.log_path = log_path;
            snapshot.pending_cancel = pending_cancel;
            snapshot.spinner_frame = spinner;
            UI::draw_run(app, snapshot);

            std::string key = Input::wait_key(120);
            if (key.empty()) {
                ++spinner;
                if (g_resized.exchange(false))
                    UI::refresh_size(app);
                continue;
            }
            if (key == "ctrl_z") {
                Term::suspend();
                UI::refresh_size(app);
                continue;
            }
            if (key == "ctrl_l") {
                UI::refresh_size(app);
                continue;
            }
            if (key == "ctrl_t") {
                app.opts.style_pref = app.theme.rich() ? 1 : 2;
                app.theme.configure(app.caps, app.opts.no_color, app.opts.glyph_pref,
                                    app.opts.style_pref);
                continue;
            }
            if (key == "?") {
                UI::help_overlay(app);
                continue;
            }
            if (key == "l" || key == "L") {
                UI::run_log_view(app, log_path);
                continue;
            }
            if (key == "ctrl_c") {
                std::string decision = UI::cancel_card(app);
                if (decision == "after_step") {
                    pending_cancel = true;
                } else if (decision == "abort") {
                    kill_step(child);
                    step.status = "PENDING";
                    progress.steps[step.id] = {"PENDING", epoch_seconds(), epoch_seconds()};
                    save_progress_now();
                    result.cancelled = true;
                    result.exit_code = Model::ExitCode::Cancelled;
                    result.failure_summary = "You cancelled the run.";
                    child_done = true;
                    child_status = 130 << 8;
                    abort_signal = false;
                    signal_exit = Model::ExitCode::Cancelled;
                    break;
                }
            }
        }
        if (abort_signal || signal_exit == Model::ExitCode::Cancelled) {
            stop_all = true;
            break;
        }

        step.duration_ms =
            std::chrono::duration_cast<std::chrono::milliseconds>(Clock::now() - step_start).count();
        int exit_code = WIFEXITED(child_status)
                            ? WEXITSTATUS(child_status)
                            : WIFSIGNALED(child_status) ? 128 + WTERMSIG(child_status) : 1;

        if (exit_code == 0) {
            std::string delta;
            bool warned = read_log_delta(log_path, start_offset, delta) &&
                          delta.find("[WARN]") != std::string::npos;
            step.status = warned ? "WARN" : "OK";
            double seconds = step.duration_ms / 1000.0;
            auto it = timings.seconds.find(step.id);
            timings.seconds[step.id] = it == timings.seconds.end()
                                           ? seconds
                                           : (it->second * 0.6 + seconds * 0.4);
            progress.steps[step.id] = {step.status, progress.steps[step.id].started_at,
                                       epoch_seconds()};
            save_progress_now();
            debug_log("step " + step.name + " -> " + step.status);
            emit_step_event(step, "finish");
        } else {
            step.status = "FAILED";
            progress.steps[step.id] = {step.status, progress.steps[step.id].started_at,
                                       epoch_seconds()};
            save_progress_now();
            emit_step_event(step, "finish");
            std::vector<std::string> tail = UI::read_log_tail(log_path, 12);
            std::string detail_text;
            for (size_t t = 0; t < tail.size(); ++t) {
                if (t)
                    detail_text += "\n";
                detail_text += tail[t];
            }
            std::string backup = read_backup_dir(paths.cache_dir);
            FailureInfo info;
            info.step_name = step.name;
            info.script_path = step.script_path;
            info.error_detail = detail_text;
            info.log_path = log_path;
            info.backup_path = backup;
            if (options.demo)
                info.repro_command = "Demo mode ran a simulated step and executed no script.";
            else
                info.repro_command = "BUNDLE_DIR=" + step_root + " bash " + script;

            if (!options.interactive) {
                result.failed_steps.push_back(step.name);
                result.failure_summary =
                    step.name + " failed with exit code " + std::to_string(exit_code) + ".";
                if (options.json) {
                    nlohmann::json event;
                    event["event"] = "error";
                    event["step"] = step.name;
                    event["exit_code"] = exit_code;
                    event["detail"] = detail_text;
                    event["log"] = log_path;
                    emit_json(event);
                } else {
                    std::cerr << "[installer] " << result.failure_summary << std::endl;
                }
                result.exit_code = Model::ExitCode::Runtime;
                stop_all = true;
                break;
            }

            bool resolved = false;
            while (!resolved) {
                std::string action = UI::failure_card(app, info);
                if (action == "retry") {
                    progress.steps[step.id] = {"PENDING", 0, 0};
                    save_progress_now();
                    retry_step = true;
                    resolved = true;
                    break;
                }
                if (action == "skip") {
                    step.status = "SKIPPED";
                    had_failure_skip = true;
                    progress.steps[step.id] = {"SKIPPED", progress.steps[step.id].started_at,
                                               epoch_seconds()};
                    save_progress_now();
                    emit_step_event(step, "finish");
                    resolved = true;
                } else if (action == "ignore") {
                    step.status = "IGNORED";
                    progress.steps[step.id] = {"IGNORED", progress.steps[step.id].started_at,
                                               epoch_seconds()};
                    save_progress_now();
                    emit_step_event(step, "finish");
                    resolved = true;
                } else if (action == "stop") {
                    result.stopped = true;
                    result.failed_steps.push_back(step.name);
                    result.failure_summary = "The run stopped after " + step.name + " failed.";
                    progress.complete = false;
                    save_progress_now();
                    stop_all = true;
                    resolved = true;
                } else {
                    std::string paused = UI::paused_screen(app, info);
                    if (paused == "stop") {
                        result.stopped = true;
                        result.failed_steps.push_back(step.name);
                        result.failure_summary =
                            "The run stopped after " + step.name + " failed.";
                        progress.complete = false;
                        save_progress_now();
                        stop_all = true;
                        resolved = true;
                    }
                }
            }
        }
        }
        if (abort_signal) {
            result.cancelled = true;
            result.exit_code = signal_exit;
            result.failure_summary = "A signal stopped the run.";
            stop_all = true;
        } else if (signal_exit == Model::ExitCode::Cancelled) {
            result.cancelled = true;
            result.exit_code = Model::ExitCode::Cancelled;
            stop_all = true;
        }
        if (stop_all)
            break;
        if (pending_cancel) {
            result.cancelled = true;
            result.exit_code = Model::ExitCode::Cancelled;
            result.failure_summary = "The run stopped after the current step.";
            progress.complete = false;
            save_progress_now();
            break;
        }
    }

    if (log_fd >= 0)
        close(log_fd);

    double elapsed_seconds = std::chrono::duration<double>(Clock::now() - run_start).count();
    result.elapsed_ms = static_cast<long long>(elapsed_seconds * 1000.0);
    result.log_path = log_path;
    result.backup_dir = read_backup_dir(paths.cache_dir);
    result.steps = steps;
    for (const auto& step : steps) {
        if (step.status == "OK")
            ++result.ok_count;
        else if (step.status == "WARN")
            ++result.warn_count;
        else if (step.status == "FAILED") {
            ++result.failed_count;
            if (std::find(result.failed_steps.begin(), result.failed_steps.end(), step.name) ==
                result.failed_steps.end())
                result.failed_steps.push_back(step.name);
        } else if (step.status == "SKIPPED") {
            ++result.skipped_count;
            result.skipped_steps.push_back(step.name);
        } else if (step.status == "IGNORED") {
            ++result.ignored_count;
            result.ignored_steps.push_back(step.name);
        }
    }
    result.run_count = static_cast<int>(steps.size());

    if (result.exit_code == Model::ExitCode::Cancelled || result.exit_code >= 128) {
        result.cancelled = true;
    } else if (result.failed_count > 0) {
        result.exit_code = Model::ExitCode::Runtime;
    } else if (result.ignored_count > 0 || had_failure_skip) {
        result.exit_code = Model::ExitCode::Partial;
    } else {
        result.exit_code = Model::ExitCode::Ok;
        progress.complete = true;
        save_progress_now();
    }

    std::string failed_packages;
    {
        std::ifstream file(paths.cache_dir + "/failed_packages.txt");
        std::string line;
        while (std::getline(file, line)) {
            if (line.empty())
                continue;
            if (!failed_packages.empty())
                failed_packages += ", ";
            failed_packages += line;
        }
    }
    if (!failed_packages.empty()) {
        std::string note = "Failed packages: " + failed_packages;
        result.failure_summary =
            result.failure_summary.empty() ? note : result.failure_summary + " " + note;
    }

    {
        std::ofstream failed_steps(paths.cache_dir + "/failed_steps.txt", std::ios::app);
        if (failed_steps) {
            for (const auto& step : steps)
                if (step.status == "IGNORED" || step.status == "FAILED")
                    failed_steps << step.name << '\n';
        }
    }

    std::string save_error;
    Model::save_timings(paths.timings_file, timings, save_error);

    if (options.json) {
        nlohmann::json event;
        event["event"] = "result";
        event["exit_code"] = result.exit_code;
        event["ok"] = result.ok_count;
        event["warn"] = result.warn_count;
        event["failed"] = result.failed_count;
        event["skipped"] = result.skipped_count;
        event["ignored"] = result.ignored_count;
        event["cancelled"] = result.cancelled;
        event["log"] = result.log_path;
        event["elapsed_ms"] = result.elapsed_ms;
        emit_json(event);
    } else if (options.plain) {
        emit_plain("Result: exit " + std::to_string(result.exit_code) + ", OK " +
                   std::to_string(result.ok_count) + ", warnings " +
                   std::to_string(result.warn_count) + ", failed " +
                   std::to_string(result.failed_count) + ", skipped " +
                   std::to_string(result.skipped_count) + ", ignored " +
                   std::to_string(result.ignored_count));
        emit_plain("Log: " + result.log_path);
    }
    return result;
}
} // namespace Runner
