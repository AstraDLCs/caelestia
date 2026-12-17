#include "Cli.hpp"

#include <fstream>
#include <sstream>

namespace {
bool take_value(int& i, int argc, char** argv, const std::string& arg, const std::string& name,
                std::string& value, std::string& error, bool& matched) {
    if (arg == name) {
        if (i + 1 >= argc) {
            error = "missing value for " + name;
            matched = true;
            return false;
        }
        value = argv[++i];
        matched = true;
        return true;
    }
    std::string prefix = name + "=";
    if (arg.rfind(prefix, 0) == 0) {
        value = arg.substr(prefix.size());
        matched = true;
        if (value.empty()) {
            error = "missing value for " + name;
            return false;
        }
        return true;
    }
    matched = false;
    return true;
}
} // namespace

bool parse_cli(int argc, char** argv, CliOptions& options, std::string& error) {
    options = CliOptions();
    bool stop_flags = false;
    for (int i = 1; i < argc; ++i) {
        std::string arg = argv[i];
        if (stop_flags) {
            if (options.bundle_dir.empty()) {
                options.bundle_dir = arg;
                continue;
            }
            error = "unexpected argument '" + arg + "'";
            return false;
        }
        if (arg == "--") {
            stop_flags = true;
            continue;
        }
        if (arg.empty() || arg[0] != '-') {
            if (!options.bundle_dir.empty()) {
                error = "unexpected argument '" + arg + "'";
                return false;
            }
            options.bundle_dir = arg;
            continue;
        }
        std::string value;
        bool matched = false;

        if (arg == "-h" || arg == "--help") {
            options.help = true;
            continue;
        }
        if (arg == "-V" || arg == "--version") {
            options.version = true;
            continue;
        }
        if (arg == "-y" || arg == "--yes") {
            options.yes = true;
            continue;
        }
        if (arg == "--no-input") {
            options.no_input = true;
            continue;
        }
        if (arg == "-n" || arg == "--dry-run") {
            options.dry_run = true;
            continue;
        }
        if (arg == "--demo") {
            options.demo = true;
            continue;
        }
        if (arg == "--json") {
            options.json = true;
            continue;
        }
        if (arg == "--plain") {
            options.plain = true;
            continue;
        }
        if (arg == "--no-color") {
            options.no_color = true;
            continue;
        }
        if (arg == "--ascii") {
            options.glyph_pref = 1;
            continue;
        }
        if (arg == "--unicode") {
            options.glyph_pref = 2;
            continue;
        }
        if (arg == "--basic") {
            options.style_pref = 1;
            continue;
        }
        if (arg == "--rich") {
            options.style_pref = 2;
            continue;
        }
        if (arg == "-d" || arg == "--debug") {
            options.debug = true;
            continue;
        }
        if (arg == "--resume") {
            options.resume = true;
            continue;
        }
        if (arg == "--no-resume") {
            options.no_resume = true;
            continue;
        }
        if (arg == "--force") {
            options.force = true;
            continue;
        }
        if (arg == "--update") {
            options.action = Model::Action::Update;
            options.action_set = true;
            continue;
        }
        if (arg == "--uninstall") {
            options.action = Model::Action::Uninstall;
            options.action_set = true;
            continue;
        }
        if (!take_value(i, argc, argv, arg, "--action", value, error, matched))
            return false;
        if (matched) {
            if (!Model::parse_action(value, options.action)) {
                error = "invalid --action value '" + value + "' (expected install, update, uninstall)";
                return false;
            }
            options.action_set = true;
            continue;
        }
        if (!take_value(i, argc, argv, arg, "--preset", value, error, matched))
            return false;
        if (matched) {
            if (value != "recommended" && value != "minimal" && value != "custom") {
                error = "invalid --preset value '" + value +
                        "' (expected recommended, minimal, custom)";
                return false;
            }
            options.preset = value;
            options.preset_set = true;
            continue;
        }
        if (!take_value(i, argc, argv, arg, "--config", value, error, matched))
            return false;
        if (matched) {
            options.config_file = value;
            continue;
        }
        if (!take_value(i, argc, argv, arg, "--save-config", value, error, matched))
            return false;
        if (matched) {
            options.save_config_file = value;
            continue;
        }
        if (!take_value(i, argc, argv, arg, "--set", value, error, matched))
            return false;
        if (matched) {
            if (value.find('=') == std::string::npos) {
                error = "--set expects ID=value, got '" + value + "'";
                return false;
            }
            options.set_values.push_back(value);
            continue;
        }
        if (!take_value(i, argc, argv, arg, "--log-file", value, error, matched))
            return false;
        if (matched) {
            options.log_file = value;
            continue;
        }
        if (!take_value(i, argc, argv, arg, "--bundle", value, error, matched))
            return false;
        if (matched) {
            options.bundle_dir = value;
            continue;
        }
        error = "unknown option '" + arg + "' (try --help)";
        return false;
    }
    if (options.resume && options.no_resume) {
        error = "--resume and --no-resume cannot be combined";
        return false;
    }
    return true;
}

void print_help(std::ostream& out) {
    out << R"(Caelestia installer

Usage:
  caelestia-install [options] [bundle-dir]

Actions:
  --action install|update|uninstall  Operation to run (default: install)
  --update                           Alias for --action update
  --uninstall                        Alias for --action uninstall

Options:
  -h, --help                 Show this help
  -V, --version              Show installer version
  --preset NAME              recommended (default), minimal, or custom
  --config FILE              Load answers JSON from FILE
  --save-config FILE         Save resolved answers JSON to FILE
  --set ID=value             Override one answer (repeatable)
  -y, --yes                  Accept defaults and run without prompts
  --no-input                 Fail instead of prompting when input is required
  -n, --dry-run              Validate and print the plan without changing anything
  --demo                     Run the interactive flow with simulated steps; make no changes
  --json                     Emit newline-delimited JSON events on stdout
  --plain                    Line-oriented text output (no full-screen UI)
  --no-color                 Disable color
  --ascii / --unicode        Choose glyph set
  --basic / --rich           Choose ASCII/monochrome or full UI style
  -d, --debug                Write debug diagnostics to stderr
  --log-file PATH            Write the run log to PATH
  --resume / --no-resume     Resume an incomplete install / ignore saved progress
  --force                    Continue past prerequisite blockers (visible in plan)
  --bundle DIR               Installer bundle directory

Exit codes:
  0 success, 2 usage/config error, 3 prerequisite blocker, 4 authorization failed,
  5 cancelled by user, 6 completed with skipped/ignored steps, 7 runtime failure,
  128+N terminated by signal (for example 130 for SIGINT).

Examples:
  caelestia-install
  caelestia-install --dry-run
  caelestia-install --preset minimal --yes
  caelestia-install --config ~/.config/caelestia-kde/answers.json --set INSTALL_SDDM=false
  caelestia-install --json --yes
  caelestia-install --action uninstall --dry-run
  caelestia-install --demo

The interactive UI supports ?, L (log), Ctrl+L (redraw), Ctrl+T (rich/basic), and Ctrl+C.
Documentation: https://github.com/caelestia-kde/caelestia
)";
}

std::string read_version(const std::string& bundle_dir) {
    std::ifstream file(bundle_dir + "/installer/data/tui.version");
    std::string value;
    if (file >> value)
        return value;
    return "dev";
}
