#include "Auth.hpp"
#include "Cli.hpp"
#include "Globals.hpp"
#include "Model.hpp"
#include "Runner.hpp"
#include "Sudo.hpp"
#include "Term.hpp"
#include "UI.hpp"
#include "json.hpp"

#include <cerrno>
#include <csignal>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <sys/wait.h>
#include <unistd.h>

namespace {
void handle_sigwinch(int) {
    g_resized = true;
}

void handle_sigint(int sig) {
    g_sigint_received = sig > 0 ? sig : SIGINT;
}

void handle_sigterm(int sig) {
    g_sigterm_received = sig > 0 ? sig : SIGTERM;
}

int signal_exit_code() {
    if (g_sigterm_received)
        return 128 + static_cast<int>(g_sigterm_received);
    if (g_sigint_received)
        return 128 + static_cast<int>(g_sigint_received);
    return 130;
}

std::string executable_dir() {
    char buf[4096];
    ssize_t len = readlink("/proc/self/exe", buf, sizeof(buf) - 1);
    if (len <= 0)
        return ".";
    buf[len] = '\0';
    std::string path(buf);
    auto slash = path.find_last_of('/');
    return slash == std::string::npos ? "." : path.substr(0, slash);
}

int run_external_script(const std::string& script) {
    Term::restore();
    Sudo::cleanup();
    pid_t child = fork();
    if (child < 0)
        return Model::ExitCode::Runtime;
    if (child == 0) {
        execlp("bash", "bash", script.c_str(), static_cast<char*>(nullptr));
        _exit(127);
    }
    int status = 0;
    while (waitpid(child, &status, 0) < 0) {
        if (errno != EINTR)
            return Model::ExitCode::Runtime;
    }
    if (WIFEXITED(status))
        return WEXITSTATUS(status);
    if (WIFSIGNALED(status))
        return 128 + WTERMSIG(status);
    return Model::ExitCode::Runtime;
}

void emit_json_error(const std::string& code, const std::string& message) {
    nlohmann::json event;
    event["event"] = "error";
    event["code"] = code;
    event["message"] = message;
    std::cout << event.dump() << "\n" << std::flush;
}

void print_plan_output(const AppContext& app, const Model::Plan& plan) {
    if (app.opts.json) {
        nlohmann::json event;
        event["event"] = "plan";
        event["plan"] = nlohmann::json::parse(Model::plan_to_json(plan));
        std::cout << event.dump() << "\n" << std::flush;
    } else {
        std::cout << Model::plan_to_text(plan) << std::flush;
    }
}

int fail_usage(const std::string& message, bool json) {
    if (json)
        emit_json_error("usage", message);
    std::cerr << "caelestia-install: " << message << "\nTry --help for usage." << std::endl;
    return Model::ExitCode::Usage;
}

bool write_saved_config(const AppContext& app, const std::string& path) {
    std::string error;
    if (!Model::save_answers_file(path, app.answers, error)) {
        if (app.opts.json)
            emit_json_error("config", error);
        std::cerr << "caelestia-install: " << error << std::endl;
        return false;
    }
    return true;
}

struct ExitGuard {
    bool active = true;
    ~ExitGuard() {
        if (active) {
            Term::restore();
            Sudo::cleanup();
        }
    }
};
} // namespace

int main(int argc, char** argv) {
    if (argc >= 3 && std::string(argv[1]) == "--caelestia-sudo-shim")
        return Sudo::shim_main(argv[2], argc - 3, argv + 3);

    CliOptions opts;
    std::string cli_error;
    if (!parse_cli(argc, argv, opts, cli_error)) {
        return fail_usage(cli_error, false);
    }
    if (opts.help) {
        print_help(std::cout);
        return Model::ExitCode::Ok;
    }
    if (opts.bundle_dir.empty())
        opts.bundle_dir = executable_dir();
    g_bundle_dir = opts.bundle_dir;
    g_debug = opts.debug;
    if (opts.version) {
        std::cout << "caelestia-install " << read_version(g_bundle_dir) << std::endl;
        return Model::ExitCode::Ok;
    }

    if (opts.demo) {
        const char* home = std::getenv("HOME");
        std::string cache_root = (home && *home) ? std::string(home) + "/.cache" : "/tmp";
        if (const char* xdg_cache = std::getenv("XDG_CACHE_HOME"))
            if (*xdg_cache)
                cache_root = xdg_cache;
        std::string demo_base = cache_root + "/caelestia-kde/demo";
        std::error_code ec;
        std::filesystem::remove_all(demo_base, ec);
        std::filesystem::create_directories(demo_base + "/config", ec);
        std::filesystem::create_directories(demo_base + "/cache", ec);
        setenv("XDG_CONFIG_HOME", (demo_base + "/config").c_str(), 1);
        setenv("XDG_CACHE_HOME", (demo_base + "/cache").c_str(), 1);
    }

    std::signal(SIGWINCH, handle_sigwinch);
    std::signal(SIGINT, handle_sigint);
    std::signal(SIGTERM, handle_sigterm);
    std::signal(SIGHUP, handle_sigterm);
    std::signal(SIGQUIT, handle_sigterm);

    Term::Caps caps = Term::detect_caps();
    bool want_tui = caps.tty && !opts.force_non_interactive() && !opts.dry_run;

    AppContext app;
    app.opts = opts;
    app.caps = caps;

    std::string load_error;
    bool theme_ok = app.theme.load(g_bundle_dir + "/installer/data/theme.json", load_error);
    bool menu_ok = Model::load_menu(g_bundle_dir + "/installer/data/menu.json", app.menu, load_error);
    if (!theme_ok || !menu_ok) {
        if (want_tui) {
            Term::init(true);
            UI::refresh_size(app);
            app.theme.configure(app.caps, opts.no_color, opts.glyph_pref, opts.style_pref);
            UI::error_screen(app, "Installer bundle data is invalid", load_error,
                             "Re-run setup.sh to restore installer/data/theme.json and menu.json.");
            Term::restore();
        } else {
            if (opts.json)
                emit_json_error("config", load_error);
            std::cerr << "caelestia-install: " << load_error << std::endl;
        }
        return Model::ExitCode::Usage;
    }
    app.theme.configure(app.caps, opts.no_color, opts.glyph_pref, opts.style_pref);

    std::map<std::string, std::string> recommended;
    Model::apply_preset(app.menu, "recommended", recommended);
    std::map<std::string, std::string> values = recommended;
    std::map<std::string, std::string> baseline = recommended;
    app.answers.preset = "recommended";

    Model::StorePaths paths = Model::store_paths();
    if (!opts.config_file.empty()) {
        Model::Answers loaded;
        if (!Model::load_answers_file(opts.config_file, loaded, load_error)) {
            return fail_usage("cannot load config: " + load_error, opts.json);
        }
        values = loaded.values;
        baseline = loaded.baseline.empty() ? values : loaded.baseline;
        app.answers.preset = loaded.preset.empty() ? "custom" : loaded.preset;
    } else if (!opts.preset_set && Model::file_exists(paths.answers_file)) {
        Model::Answers loaded;
        if (Model::load_answers_file(paths.answers_file, loaded, load_error)) {
            values = loaded.values;
            baseline = loaded.baseline.empty() ? values : loaded.baseline;
            app.answers.preset = loaded.preset.empty() ? "custom" : loaded.preset;
        } else if (opts.debug) {
            std::cerr << "[installer] ignored saved answers: " << load_error << std::endl;
        }
    }
    if (opts.preset_set) {
        Model::apply_preset(app.menu, opts.preset, values);
        baseline = values;
        app.answers.preset = opts.preset;
    }
    for (const auto& assignment : opts.set_values) {
        auto eq = assignment.find('=');
        std::string id = assignment.substr(0, eq);
        std::string value = assignment.substr(eq + 1);
        const Model::Choice* choice = app.menu.find(id);
        if (!choice) {
            return fail_usage("unknown answer id in --set: '" + id + "'", opts.json);
        }
        if (choice->type == "boolean" && value != "true" && value != "false") {
            return fail_usage("--set " + id + " expects true or false", opts.json);
        }
        if (choice->type == "select" &&
            std::find(choice->options.begin(), choice->options.end(), value) ==
                choice->options.end()) {
            return fail_usage("--set " + id + " has invalid value '" + value + "'", opts.json);
        }
        values[id] = value;
    }
    Model::normalize_answers(app.menu, values);
    if (!Model::validate_answer_values(app.menu, values, load_error)) {
        return fail_usage("invalid answers: " + load_error, opts.json);
    }
    app.answers.values = values;
    app.answers.baseline = baseline;

    app.facts = Model::detect_facts(g_bundle_dir);
    if (g_base_distro.empty())
        g_base_distro = app.facts.base_distro;

    ExitGuard guard;

    Model::Action action = opts.action;
    bool action_from_menu = false;
    if (want_tui && !opts.action_set) {
        Term::init(true);
        UI::refresh_size(app);
        app.theme.configure(app.caps, opts.no_color, opts.glyph_pref, opts.style_pref);
        std::string chosen = UI::start_screen(app);
        if (chosen == "exit" || g_quit) {
            Term::restore();
            return g_quit ? signal_exit_code() : Model::ExitCode::Ok;
        }
        if (!Model::parse_action(chosen, action))
            action = Model::Action::Install;
        action_from_menu = true;
    }
    app.action = action;

    if (action == Model::Action::Exit) {
        Term::restore();
        return Model::ExitCode::Ok;
    }

    if (!opts.save_config_file.empty())
        if (!write_saved_config(app, opts.save_config_file))
            return Model::ExitCode::Usage;

    auto make_plan = [&](bool force) {
        Model::refresh_findings(app.facts);
        return Model::build_plan(action, app.menu, app.answers, app.facts, force);
    };

    bool logout = false;
    auto run_demo_action = [&](const Model::Plan& plan, bool interactive_ui) -> int {
        Runner::RunOptions run_opts;
        run_opts.interactive = interactive_ui;
        run_opts.json = opts.json;
        run_opts.plain = !interactive_ui && !opts.json;
        run_opts.resume = false;
        run_opts.no_resume = true;
        run_opts.demo = true;
        run_opts.run_id = Model::make_run_id();
        run_opts.log_path = opts.log_file;
        run_opts.plan_hash = plan.hash;
        run_opts.answers = app.answers.values;
        run_opts.bundle_dir = g_bundle_dir;
        app.run_id = run_opts.run_id;
        app.log_path = run_opts.log_path;
        Model::RunResult result = Runner::execute(app, plan, run_opts);
        if (interactive_ui) {
            logout = UI::result_screen(app, result);
            Term::restore();
            Sudo::cleanup();
            guard.active = false;
            if (result.exit_code == Model::ExitCode::Ok && !logout)
                std::cout << "\nDemo run complete. This run changed nothing.\n";
        }
        return result.exit_code;
    };

    if (action == Model::Action::Update || action == Model::Action::Uninstall) {
        Model::Plan plan = make_plan(opts.force);
        if (want_tui) {
            while (!g_quit) {
                if (!UI::plan_screen(app, plan)) {
                    if (action_from_menu) {
                        std::string chosen = UI::start_screen(app);
                        if (chosen == "exit" || g_quit) {
                            Term::restore();
                            return g_quit ? signal_exit_code() : Model::ExitCode::Ok;
                        }
                        if (!Model::parse_action(chosen, action) || action == Model::Action::Exit)
                            return Model::ExitCode::Ok;
                        app.action = action;
                        if (action == Model::Action::Install)
                            break;
                        plan = make_plan(opts.force);
                        continue;
                    }
                    return Model::ExitCode::Cancelled;
                }
                break;
            }
            if (action != Model::Action::Install) {
                if (!plan.blockers.empty() && !opts.force) {
                    UI::error_screen(app, "The installer cannot run this action",
                                     plan.blockers.front().title + ": " + plan.blockers.front().detail,
                                     plan.blockers.front().fix);
                    return Model::ExitCode::Prerequisite;
                }
                if (opts.demo)
                    return run_demo_action(plan, true);
                std::string script = g_bundle_dir +
                                     (action == Model::Action::Update ? "/update.sh" : "/uninstall.sh");
                guard.active = false;
                return run_external_script(script);
            }
        } else {
            if (!opts.yes && !opts.dry_run) {
                return fail_usage("non-interactive update/uninstall requires --yes", opts.json);
            }
            if (!plan.blockers.empty() && !opts.force) {
                print_plan_output(app, plan);
                return Model::ExitCode::Prerequisite;
            }
            if (opts.dry_run) {
                print_plan_output(app, plan);
                return Model::ExitCode::Ok;
            }
            if (opts.demo)
                return run_demo_action(plan, false);
            std::string script = g_bundle_dir +
                                 (action == Model::Action::Update ? "/update.sh" : "/uninstall.sh");
            guard.active = false;
            return run_external_script(script);
        }
    }

    // Install flow
    bool resume_requested = false;
    std::string resume_run_id;
    std::string resume_log_path;
    if (want_tui) {
        Term::init(true);
        UI::refresh_size(app);
        app.theme.configure(app.caps, opts.no_color, opts.glyph_pref, opts.style_pref);
        if (!opts.no_resume && Model::file_exists(paths.progress_file)) {
            Model::Progress progress;
            std::string progress_error;
            if (Model::load_progress(paths.progress_file, progress, progress_error) &&
                progress.action == "install" && !progress.complete) {
                if (opts.resume) {
                    resume_requested = true;
                    resume_run_id = progress.run_id;
                    resume_log_path = progress.log_path;
                } else {
                    int choice = UI::resume_screen(app, progress);
                    if (g_debug)
                        std::cerr << "[installer] resume screen choice: " << choice << std::endl;
                    if (choice == 0) {
                        resume_requested = true;
                        resume_run_id = progress.run_id;
                        resume_log_path = progress.log_path;
                    } else if (choice == 1) {
                        Model::remove_progress(paths.progress_file);
                    } else if (choice == 2) {
                        Term::restore();
                        return Model::ExitCode::Cancelled;
                    }
                }
            }
        }
    }

    auto noninteractive_install = [&]() -> int {
        Model::Plan plan = make_plan(opts.force);
        if (!plan.blockers.empty() && !opts.force) {
            print_plan_output(app, plan);
            if (!opts.json)
                std::cerr << "caelestia-install: prerequisites are not met (use --force to override)"
                          << std::endl;
            return Model::ExitCode::Prerequisite;
        }
        if (opts.json && !opts.yes && !opts.dry_run) {
            emit_json_error("usage", "non-interactive --json runs require --yes");
            return Model::ExitCode::Usage;
        }
        if (opts.no_input && !opts.yes && !opts.dry_run) {
            return fail_usage("non-interactive install requires --yes with --no-input", opts.json);
        }
        if (opts.dry_run) {
            print_plan_output(app, plan);
            return Model::ExitCode::Ok;
        }
        print_plan_output(app, plan);
        if (!opts.yes && !opts.json && caps.tty) {
            std::cout << "Begin install? [y/N]: " << std::flush;
            std::string answer;
            if (!std::getline(std::cin, answer))
                answer = "";
            answer = Model::trim_copy(answer);
            if (answer != "y" && answer != "Y" && answer != "yes" && answer != "YES") {
                std::cout << "Cancelled.\n";
                return Model::ExitCode::Cancelled;
            }
        } else if (!opts.yes && !opts.json && !caps.tty) {
            return fail_usage("non-interactive install requires --yes", opts.json);
        }
        if (!opts.demo) {
            bool authorized = Auth::prepare_without_password();
            if (!authorized && caps.tty && !opts.no_input && !opts.json)
                authorized = Auth::authorize_in_terminal_and_prepare();
            if (!authorized)
                authorized = Auth::authorize_with_askpass_and_prepare();
            if (!authorized) {
                std::string message =
                    "administrator authorization is required; run sudo -v first or configure an "
                    "askpass helper";
                if (opts.json)
                    emit_json_error("auth", message);
                else
                    std::cerr << "caelestia-install: " << message << std::endl;
                return Model::ExitCode::Auth;
            }
            std::string save_error;
            if (!Model::write_install_env(paths.install_env, app.answers.values, save_error)) {
                if (opts.json)
                    emit_json_error("config", save_error);
                else
                    std::cerr << "caelestia-install: " << save_error << std::endl;
                return Model::ExitCode::Runtime;
            }
            app.answers.preset = Model::detect_preset(app.menu, app.answers.values);
            Model::save_answers_file(paths.answers_file, app.answers, save_error);
        }
        Runner::RunOptions run_opts;
        run_opts.interactive = false;
        run_opts.demo = opts.demo;
        run_opts.json = opts.json;
        run_opts.plain = !opts.json;
        run_opts.resume = false;
        run_opts.no_resume = true;
        run_opts.run_id = Model::make_run_id();
        run_opts.log_path = opts.log_file;
        run_opts.plan_hash = plan.hash;
        run_opts.answers = app.answers.values;
        run_opts.bundle_dir = g_bundle_dir;
        app.run_id = run_opts.run_id;
        app.log_path = run_opts.log_path;
        Model::RunResult result = Runner::execute(app, plan, run_opts);
        if (app.answers.is_true("REMOVE_CACHE") && result.exit_code == Model::ExitCode::Ok)
            Model::clear_build_cache(paths.cache_dir);
        return result.exit_code;
    };

    if (!want_tui)
        return noninteractive_install();

    bool completed = false;
    int exit_code = Model::ExitCode::Ok;
    bool resume_flow = resume_requested;
    while (!g_quit && !completed) {
        if (resume_flow) {
            resume_flow = false;
        } else if (!UI::preflight_screen(app)) {
            std::string chosen = UI::start_screen(app);
            if (chosen == "install")
                continue;
            if (!Model::parse_action(chosen, action) || action == Model::Action::Exit) {
                Term::restore();
                return g_quit ? signal_exit_code() : Model::ExitCode::Ok;
            }
            app.action = action;
            if (action != Model::Action::Install) {
                // Delegate update/uninstall to the same branch used above.
                Model::Plan plan = make_plan(opts.force);
                if (!UI::plan_screen(app, plan)) {
                    if (action_from_menu)
                        continue;
                    Term::restore();
                    return Model::ExitCode::Cancelled;
                }
                if (!plan.blockers.empty() && !opts.force) {
                    UI::error_screen(app, "The installer cannot run this action",
                                     plan.blockers.front().title + ": " + plan.blockers.front().detail,
                                     plan.blockers.front().fix);
                    Term::restore();
                    return Model::ExitCode::Prerequisite;
                }
                if (opts.demo)
                    return run_demo_action(plan, true);
                std::string script = g_bundle_dir +
                                     (action == Model::Action::Update ? "/update.sh" : "/uninstall.sh");
                guard.active = false;
                return run_external_script(script);
            }
            continue;
        }
        if (!resume_requested) {
            std::string preset = UI::preset_screen(app);
            if (preset == "back")
                continue;
            if (preset == "recommended" || preset == "minimal") {
                Model::apply_preset(app.menu, preset, app.answers.values);
                app.answers.preset = preset;
                Model::normalize_answers(app.menu, app.answers.values);
            } else if (preset == "edit") {
                if (!UI::questions_screen(app))
                    continue;
            }
        }

        bool confirmed = false;
        while (!g_quit && !confirmed) {
            Model::Plan plan = make_plan(opts.force);
            if (!UI::plan_screen(app, plan))
                break;
            if (!opts.demo) {
                std::string save_error;
                if (!Model::write_install_env(paths.install_env, app.answers.values, save_error)) {
                    UI::error_screen(app, "The installer cannot save your answers", save_error,
                                     "Check permissions on ~/.config/caelestia-kde and retry.");
                    continue;
                }
                app.answers.preset = Model::detect_preset(app.menu, app.answers.values);
                Model::save_answers_file(paths.answers_file, app.answers, save_error);
                if (!UI::auth_screen(app))
                    continue;
            }
            Runner::RunOptions run_opts;
            run_opts.interactive = true;
            run_opts.demo = opts.demo;
            run_opts.json = false;
            run_opts.plain = false;
            run_opts.resume = resume_requested;
            run_opts.no_resume = opts.demo ? true : opts.no_resume;
            run_opts.run_id = resume_requested && !resume_run_id.empty() ? resume_run_id
                                                                        : Model::make_run_id();
            run_opts.log_path = !opts.log_file.empty() ? opts.log_file
                               : resume_requested && !resume_log_path.empty() ? resume_log_path
                                                                             : "";
            run_opts.plan_hash = plan.hash;
            run_opts.answers = app.answers.values;
            run_opts.bundle_dir = g_bundle_dir;
            app.run_id = run_opts.run_id;
            app.log_path = run_opts.log_path;
            Model::RunResult result = Runner::execute(app, plan, run_opts);
            exit_code = result.exit_code;
            logout = UI::result_screen(app, result);
            completed = true;
            confirmed = true;
        }
    }
    if (!completed && (g_quit || g_sigint_received || g_sigterm_received))
        exit_code = signal_exit_code();
    if (app.answers.is_true("REMOVE_CACHE") && exit_code == Model::ExitCode::Ok)
        Model::clear_build_cache(paths.cache_dir);
    Term::restore();
    Sudo::cleanup();
    guard.active = false;
    if (logout && !opts.demo) {
        std::cout << "\nLogging out...\n";
        if (run_shell("qdbus6 org.kde.Shutdown /Shutdown org.kde.Shutdown.logout 2>/dev/null") != 0)
            std::cerr << "[installer] warning: the session did not accept the logout request; log "
                         "out manually."
                      << std::endl;
    } else if (exit_code == Model::ExitCode::Ok) {
        if (opts.demo)
            std::cout << "\nDemo run complete. This run changed nothing.\n";
        else
            std::cout << "\nCaelestia installation complete. Log out and back in to activate your "
                         "new session.\n";
    }
    return exit_code;
}
