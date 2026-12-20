#include "Canvas.hpp"
#include "Cli.hpp"
#include "Globals.hpp"
#include "Input.hpp"
#include "Model.hpp"
#include "StepPolicy.hpp"
#include "Term.hpp"
#include "Theme.hpp"

#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <sstream>
#include <string>
#include <unistd.h>
#include <vector>

#ifndef TUI_TEST_ROOT
#define TUI_TEST_ROOT "."
#endif

namespace {
int failures = 0;

void check(bool condition, const std::string& message) {
    if (!condition) {
        std::cerr << "FAIL: " << message << "\n";
        ++failures;
    }
}

std::string temp_dir() {
    std::string tmpl = (std::filesystem::temp_directory_path() / "caelestia-tui-tests-XXXXXX").string();
    std::vector<char> buf(tmpl.begin(), tmpl.end());
    buf.push_back('\0');
    char* dir = mkdtemp(buf.data());
    return dir ? std::string(dir) : std::string("/tmp");
}

void test_cli() {
    std::vector<std::string> args = {"caelestia-install", "--preset", "minimal", "--set",
                                     "INSTALL_SDDM=false", "--set", "DEFAULT_SHELL=bash",
                                     "--dry-run", "--json", "--no-color", "--ascii", "--bundle",
                                     "/tmp/bundle"};
    std::vector<char*> argv;
    for (auto& arg : args)
        argv.push_back(arg.data());
    CliOptions opts;
    std::string error;
    check(parse_cli(static_cast<int>(argv.size()), argv.data(), opts, error),
          "cli parses valid flags: " + error);
    check(opts.preset == "minimal" && opts.preset_set, "preset parsed");
    check(opts.set_values.size() == 2, "set values parsed");
    check(opts.dry_run && opts.json && opts.no_color && opts.glyph_pref == 1,
          "boolean flags parsed");
    check(opts.bundle_dir == "/tmp/bundle", "bundle dir parsed");

    std::vector<std::string> bad_args = {"caelestia-install", "--set", "MISSING_EQUALS"};
    std::vector<char*> bad_argv;
    for (auto& arg : bad_args)
        bad_argv.push_back(arg.data());
    CliOptions bad;
    std::string bad_error;
    check(!parse_cli(static_cast<int>(bad_argv.size()), bad_argv.data(), bad, bad_error),
          "--set without '=' is rejected");
    check(bad_error.find("ID=value") != std::string::npos, "set error explains ID=value");

    std::vector<std::string> alias_args = {"caelestia-install", "--uninstall"};
    std::vector<char*> alias_argv;
    for (auto& arg : alias_args)
        alias_argv.push_back(arg.data());
    CliOptions alias;
    check(parse_cli(static_cast<int>(alias_argv.size()), alias_argv.data(), alias, error),
          "uninstall alias parses");
    check(alias.action == Model::Action::Uninstall && alias.action_set, "uninstall alias sets action");

    std::vector<std::string> demo_args = {"caelestia-install", "--demo"};
    std::vector<char*> demo_argv;
    for (auto& arg : demo_args)
        demo_argv.push_back(arg.data());
    CliOptions demo_opts;
    check(parse_cli(static_cast<int>(demo_argv.size()), demo_argv.data(), demo_opts, error),
          "demo flag parses");
    check(demo_opts.demo && !demo_opts.force_non_interactive(), "demo keeps interactive mode");

    std::vector<std::string> resume_args = {"caelestia-install", "--resume", "--no-resume"};
    std::vector<char*> resume_argv;
    for (auto& arg : resume_args)
        resume_argv.push_back(arg.data());
    CliOptions resume_opts;
    check(!parse_cli(static_cast<int>(resume_argv.size()), resume_argv.data(), resume_opts,
                     error),
          "conflicting resume flags rejected");
    check(error.find("cannot be combined") != std::string::npos,
          "resume conflict error explains the problem");
}

void test_menu_and_presets(const Model::Menu& menu, const std::string& root) {
    auto flat = menu.flat();
    check(!flat.empty(), "menu has choices");
    for (const auto& choice : flat) {
        check(Model::row_state(choice, {}).show ||
                  choice.id == "INSTALL_FISH" || choice.id == "INSTALL_ZSH",
              "only INSTALL_FISH and INSTALL_ZSH are hidden from rows: " + choice.id);
    }
    const Model::Choice* sddm_variant = menu.find("SDDM_THEME_VARIANT");
    check(sddm_variant != nullptr, "menu has SDDM theme variant");
    if (sddm_variant) {
        check(!Model::row_state(*sddm_variant, {{"INSTALL_SDDM", "false"}}).enabled,
              "SDDM variant disabled when SDDM off");
        check(Model::row_state(*sddm_variant, {{"INSTALL_SDDM", "true"}}).enabled,
              "SDDM variant enabled when SDDM on");
    }

    for (const char* preset : {"recommended", "minimal"}) {
        std::map<std::string, std::string> answers;
        Model::apply_preset(menu, preset, answers);
        std::string error;
        check(Model::validate_answer_values(menu, answers, error),
              std::string(preset) + " preset validates: " + error);
        for (const auto& choice : flat)
            check(answers.count(choice.id) == 1,
                  std::string(preset) + " covers answer " + choice.id);
        check(Model::detect_preset(menu, answers) == preset,
              std::string(preset) + " preset round-trips");
    }
    std::map<std::string, std::string> answers;
    Model::apply_preset(menu, "recommended", answers);
    check(answers["DEFAULT_SHELL"] == "zsh", "recommended preset defaults to zsh");
    check(answers["INSTALL_ZSH"] == "true" && answers["INSTALL_FISH"] == "false",
          "zsh choice derives INSTALL_ZSH and clears INSTALL_FISH");
    answers["DEFAULT_SHELL"] = "fish";
    Model::normalize_answers(menu, answers);
    check(answers["INSTALL_FISH"] == "true" && answers["INSTALL_ZSH"] == "false",
          "fish choice derives INSTALL_FISH and clears INSTALL_ZSH");
    answers["DEFAULT_SHELL"] = "bash";
    Model::normalize_answers(menu, answers);
    check(answers["INSTALL_FISH"] == "false", "shell choice derives INSTALL_FISH");
    check(answers["INSTALL_ZSH"] == "false", "shell choice derives INSTALL_ZSH");
    check(Model::detect_preset(menu, answers) == "custom", "edited preset becomes custom");

    std::string error;
    check(!Model::validate_answer_values(menu, {{"UNKNOWN_ID", "true"}}, error),
          "unknown answer id rejected");
    check(!Model::validate_answer_values(menu, {{"INSTALL_SDDM", "yes"}}, error),
          "non-boolean boolean value rejected");
    check(!Model::validate_answer_values(menu, {{"DEFAULT_SHELL", "csh"}}, error),
          "invalid select value rejected");

    check(Model::file_exists(root + "/installer/data/theme.json"), "test root resolves bundle");

    std::string dir = temp_dir();
    std::string bad_menu_path = dir + "/menu.json";
    {
        std::ofstream bad_menu(bad_menu_path, std::ios::trunc);
        bad_menu << R"({"menu":[{"type":"submenu","id":"g","items":[{"type":"select","id":"S","options":[1]}]}]})";
    }
    Model::Menu bad_menu;
    std::string bad_error;
    check(!Model::load_menu(bad_menu_path, bad_menu, bad_error),
          "menu select with non-string options rejected");
    std::error_code ec;
    std::filesystem::remove_all(dir, ec);
}

void test_policy_and_plan(const Model::Menu& menu) {
    std::map<std::string, std::string> answers;
    Model::apply_preset(menu, "recommended", answers);
    Model::Answers a;
    a.values = answers;
    a.baseline = answers;
    Model::Facts facts;
    facts.base_distro = "arch";
    facts.package_manager = "pacman";
    facts.sudo = true;
    facts.tty = true;
    facts.network = true;
    facts.free_bytes = 20LL * 1024 * 1024 * 1024;
    auto plan = Model::build_plan(Model::Action::Install, menu, a, facts, false);
    check(plan.blockers.empty(), "clean facts produce no blockers");
    check(plan.run_count > 0, "plan has runnable steps");
    check(plan.skip_count >= 1, "recommended plan skips optional apps");
    check(plan.hash.size() == 16, "plan hash is 16 hex chars");
    std::string text = Model::plan_to_text(plan);
    check(text.find("Install optional components") != std::string::npos,
          "plan text lists steps");
    std::string json = Model::plan_to_json(plan);
    check(json.find("\"run_count\"") != std::string::npos, "plan JSON has run_count");

    a.values["SKIP_SYSTEM_UPDATE"] = "true";
    a.values["INSTALL_SDDM"] = "false";
    auto skipped = Model::build_plan(Model::Action::Install, menu, a, facts, false);
    check(skipped.skip_count > plan.skip_count, "disabling options increases skips");
    check(skipped.changed_answers.size() >= 2, "changed answers tracked from baseline");
    check(skipped.hash != plan.hash, "plan hash changes with answers");

    Model::Facts blocked = facts;
    blocked.findings.push_back({Model::Finding::Level::Blocker, "blocker", "detail", "fix"});
    auto blocked_plan = Model::build_plan(Model::Action::Install, menu, a, blocked, false);
    check(!blocked_plan.blockers.empty(), "blockers copied into plan");

    a.values["INSTALL_SDDM"] = "true";
    auto update = Model::build_plan(Model::Action::Update, menu, a, facts, false);
    check(update.run_count == 1 && update.items.front().step.id == "update", "update plan");
    auto uninstall = Model::build_plan(Model::Action::Uninstall, menu, a, facts, false);
    check(uninstall.destructive, "uninstall plan is destructive");

    check(!StepPolicy::skip_reason("Update system", {{"SKIP_SYSTEM_UPDATE", "false"}}).empty() == false,
          "policy allows system update by default");
    check(StepPolicy::skip_reason("Update system", {{"SKIP_SYSTEM_UPDATE", "true"}}) ==
              "system update is off",
          "policy reports skip reason");
}

void test_persistence() {
    std::string dir = temp_dir();
    Model::Answers answers;
    answers.preset = "custom";
    answers.values = {{"INSTALL_SDDM", "false"}, {"DEFAULT_SHELL", "bash"}};
    answers.baseline = {{"INSTALL_SDDM", "true"}, {"DEFAULT_SHELL", "fish"}};
    std::string path = dir + "/answers.json";
    std::string error;
    check(Model::save_answers_file(path, answers, error), "save answers: " + error);
    Model::Answers loaded;
    check(Model::load_answers_file(path, loaded, error), "load answers: " + error);
    check(loaded.values == answers.values && loaded.baseline == answers.baseline &&
              loaded.preset == "custom",
          "answers round-trip");
    {
        std::ofstream bad(path, std::ios::trunc);
        bad << "{ broken";
    }
    check(!Model::load_answers_file(path, loaded, error), "broken answers file rejected");

    Model::Progress progress;
    progress.run_id = "run-1";
    progress.plan_hash = "abc";
    progress.log_path = dir + "/log";
    progress.action = "install";
    progress.steps["packages"] = {"OK", 10, 20};
    std::string progress_path = dir + "/progress.json";
    check(Model::save_progress(progress_path, progress, error), "save progress: " + error);
    Model::Progress loaded_progress;
    check(Model::load_progress(progress_path, loaded_progress, error), "load progress: " + error);
    check(loaded_progress.steps["packages"].status == "OK" && loaded_progress.run_id == "run-1",
          "progress round-trip");
    check(Model::remove_progress(progress_path) && !Model::file_exists(progress_path),
          "progress removed");

    Model::Timings timings;
    timings.seconds["packages"] = 2.5;
    std::string timings_path = dir + "/timings.json";
    check(Model::save_timings(timings_path, timings, error), "save timings: " + error);
    Model::Timings loaded_timings;
    check(Model::load_timings(timings_path, loaded_timings), "load timings");
    check(loaded_timings.seconds["packages"] == 2.5, "timings round-trip");

    std::string env_path = dir + "/install.env";
    check(Model::write_install_env(env_path, {{"KEY", "va'lue"}, {"BAD-KEY", "x"}}, error),
          "write install.env");
    std::ifstream env_file(env_path);
    std::stringstream env_text;
    env_text << env_file.rdbuf();
    check(env_text.str().find("KEY='va'\\''lue'") != std::string::npos,
          "install.env escapes single quotes");
    check(env_text.str().find("BAD-KEY") == std::string::npos,
          "install.env rejects invalid keys");

    check(Model::format_duration(0) == "0s", "format zero duration");
    check(Model::format_duration(65) == "1m 05s", "format minute duration");
    check(Model::format_duration(3661) == "1h 01m", "format hour duration");

    std::string cache = dir + "/cache";
    std::filesystem::create_directories(cache + "/makepkg-build");
    std::filesystem::create_directories(cache + "/logs");
    {
        std::ofstream build_file(cache + "/makepkg-build/artifact");
        build_file << "x";
        std::ofstream log_file(cache + "/logs/run.log");
        log_file << "keep";
        std::ofstream timings_file(cache + "/timings.json");
        timings_file << "{}";
    }
    Model::clear_build_cache(cache);
    check(!Model::file_exists(cache + "/makepkg-build"), "build cache removed");
    check(Model::file_exists(cache + "/logs/run.log") &&
              Model::file_exists(cache + "/timings.json"),
          "clear_build_cache keeps logs and timings");

    std::error_code ec;
    std::filesystem::remove_all(dir, ec);
}

void test_canvas_and_theme(const std::string& root) {
    check(CanvasUtil::display_width("hello") == 5, "ascii width");
    check(CanvasUtil::display_width("héllo") == 5, "utf8 width");
    check(CanvasUtil::display_width("你好") == 4, "cjk width");
    check(CanvasUtil::display_width("\x1b[31mred\x1b[0m") == 3, "ansi stripped for width");

    std::string fitted = CanvasUtil::fit_text("你好世界你好", 5);
    check(CanvasUtil::display_width(fitted) <= 5, "fit respects wide width");
    check(fitted.find("\xEF\xBF\xBD") == std::string::npos, "fit does not corrupt utf8");
    auto wrapped = CanvasUtil::wrap_text("one two three four five", 10);
    bool width_ok = true;
    for (const auto& line : wrapped)
        if (CanvasUtil::display_width(line) > 10)
            width_ok = false;
    check(width_ok && wrapped.size() > 1, "wrapping respects width");

    Theme theme;
    std::string error;
    check(theme.load(root + "/installer/data/theme.json", error), "theme loads: " + error);
    Term::Caps caps;
    caps.tty = true;
    caps.color = true;
    caps.unicode = true;
    caps.depth = 3;
    theme.configure(caps, false, 2, 2);
    check(theme.color_enabled() && theme.unicode() && theme.rich(), "rich theme configured");
    check(theme.glyph("ok").size() > 0, "theme provides glyphs");
    check(theme.spinner(0).size() > 0 && theme.spinner(1).size() > 0,
          "spinner frames present");
    check(theme.splash_author() == "ladybug-me" && theme.splash_co_author() == "0xSolanaceae",
          "theme carries both credits");
    caps.unicode = false;
    theme.configure(caps, false, 1, 2);
    check(theme.glyph("ok") == "[OK]", "ascii mode falls back to ascii glyphs");
    caps.unicode = true;
    theme.configure(caps, false, 2, 2);
    check(theme.glyph("ok") == "✓", "unicode mode uses configured glyphs");

    caps.depth = 0;
    Theme no_color;
    check(no_color.load(root + "/installer/data/theme.json", error), "theme reloads");
    no_color.configure(caps, true, 1, 1);
    check(!no_color.color_enabled() && !no_color.unicode() && !no_color.rich(),
          "basic no-color configuration");
    Canvas canvas(60, 10);
    canvas.clear();
    canvas.box(0, 0, 60, 10, "TITLE", Role::Primary, Role::Panel, Role::Primary, false);
    canvas.put(2, 2, "hello");
    std::string rendered = canvas.render(no_color);
    check(rendered.find("\x1b[38;") == std::string::npos &&
              rendered.find("\x1b[48;") == std::string::npos,
          "no color mode emits no color SGR");
    check(rendered.find("TITLE") != std::string::npos, "canvas renders text");

    caps.depth = 3;
    Theme color_theme;
    color_theme.load(root + "/installer/data/theme.json", error);
    color_theme.configure(caps, false, 2, 2);
    Canvas unicode_box(40, 8);
    unicode_box.clear();
    unicode_box.box(0, 0, 40, 8, "BOX", Role::Primary, Role::Panel, Role::Primary, true);
    std::string uni = unicode_box.render(color_theme);
    check(uni.find("╭") != std::string::npos && uni.find("╮") != std::string::npos,
          "unicode box borders rendered");
    check(uni.find("\x1b[38;2;") != std::string::npos, "truecolor SGR emitted");

    Canvas sized(80, 24);
    sized.clear();
    sized.put_wrapped(2, 2, 20, 5, "The quick brown fox jumps over the lazy dog", Role::Foreground,
                      Role::Surface);
    std::string lines = sized.render(color_theme);
    check(lines.size() > 0, "80x24 canvas renders");
    Canvas tiny(40, 12);
    tiny.clear();
    tiny.put(0, 0, "small");
    check(tiny.render(color_theme).find("small") != std::string::npos, "40x12 canvas renders");

    std::string gray_dir = temp_dir();
    std::string gray_path = gray_dir + "/theme-256.json";
    {
        std::ofstream gray_file(gray_path, std::ios::trunc);
        gray_file << R"({"palette":{"surface":"#000000","on_surface":"#ffffff","accent":"#f8f8f8"}})";
    }
    Theme gray_theme;
    check(gray_theme.load(gray_path, error), "grayscale theme loads: " + error);
    Term::Caps gray_caps;
    gray_caps.tty = true;
    gray_caps.color = true;
    gray_caps.unicode = true;
    gray_caps.depth = 2;
    gray_theme.configure(gray_caps, false, 2, 2);
    check(gray_theme.sgr(Role::Accent).find(";5;256m") == std::string::npos,
          "256-color grayscale mapping stays in range");
    std::error_code gray_ec;
    std::filesystem::remove_all(gray_dir, gray_ec);
}

void test_input() {
    auto split_escape = Input::decode("\x1b");
    check(!split_escape.complete, "lone ESC is incomplete");
    auto up = Input::decode("\x1b[A");
    check(up.complete && up.key == "KEY_up", "arrow up decodes");
    auto paste = Input::decode("\x1b[200~hello world\x1b[201~rest");
    check(paste.complete && paste.key == "paste:hello world" && paste.consumed == 23,
          "bracketed paste decodes");
    auto enter = Input::decode("\r");
    check(enter.key == "enter", "enter decodes");
    auto ctrl_c = Input::decode(std::string(1, '\x03'));
    check(ctrl_c.key == "ctrl_c", "ctrl-c decodes");
    auto utf8 = Input::decode("é");
    check(utf8.complete && utf8.key == "é" && utf8.consumed == 2, "utf8 character decodes");
    auto incomplete_utf8 = Input::decode("\xC3");
    check(!incomplete_utf8.complete, "incomplete utf8 waits");
    auto unknown = Input::decode("\x1b[99~");
    check(unknown.complete, "unknown CSI completes");

    check(Input::is_text_input("a"), "ascii text input accepted");
    check(Input::is_text_input("é"), "utf8 text input accepted");
    check(!Input::is_text_input("unknown"), "unknown key name is not text input");
    check(!Input::is_text_input("alt_a"), "alt key name is not text input");
    check(!Input::is_text_input("KEY_up"), "named key is not text input");
    check(!Input::is_text_input("\x03"), "control byte is not text input");
    std::string value = "aé";
    Input::pop_last_utf8(value);
    check(value == "a", "utf8 backspace removes one codepoint");
}
} // namespace

int main() {
    std::string root = TUI_TEST_ROOT;
    std::string error;
    Model::Menu menu;
    check(Model::load_menu(root + "/installer/data/menu.json", menu, error),
          "menu loads: " + error);
    test_cli();
    test_menu_and_presets(menu, root);
    test_policy_and_plan(menu);
    test_persistence();
    test_canvas_and_theme(root);
    test_input();
    if (failures > 0) {
        std::cerr << failures << " TUI test check(s) failed\n";
        return 1;
    }
    std::cout << "TUI tests passed\n";
    return 0;
}
