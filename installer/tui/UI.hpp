#pragma once

#include "Cli.hpp"
#include "Model.hpp"
#include "Term.hpp"
#include "Theme.hpp"

#include <string>
#include <vector>

struct AppContext {
    CliOptions opts;
    Model::Menu menu;
    Model::Answers answers;
    Model::Facts facts;
    Theme theme;
    Term::Caps caps;
    Model::Action action = Model::Action::Install;
    std::string run_id;
    std::string log_path;
};

struct RunSnapshot {
    const Model::Plan* plan = nullptr;
    std::vector<Model::Step> steps;
    size_t current_index = 0;
    double elapsed_seconds = 0;
    double estimate_seconds = 0;
    std::string detail;
    std::string log_path;
    bool paused = false;
    bool pending_cancel = false;
    size_t spinner_frame = 0;
};

struct FailureInfo {
    std::string step_name;
    std::string script_path;
    std::string error_detail;
    std::string log_path;
    std::string backup_path;
    std::string repro_command;
};

namespace UI {
void refresh_size(AppContext& app);
bool ensure_size(AppContext& app);

std::string start_screen(AppContext& app);
bool preflight_screen(AppContext& app);
std::string preset_screen(AppContext& app);
bool questions_screen(AppContext& app);
bool auth_screen(AppContext& app);
bool plan_screen(AppContext& app, const Model::Plan& plan);

void draw_run(AppContext& app, const RunSnapshot& snapshot);
std::string failure_card(AppContext& app, const FailureInfo& info);
std::string paused_screen(AppContext& app, const FailureInfo& info);
std::string cancel_card(AppContext& app);
void run_log_view(AppContext& app, const std::string& log_path);
bool result_screen(AppContext& app, const Model::RunResult& result);
int resume_screen(AppContext& app, const Model::Progress& progress);
bool confirm_typed(AppContext& app, const std::string& title, const std::string& prompt,
                   const std::string& expected);
void help_overlay(AppContext& app);
void error_screen(AppContext& app, const std::string& title, const std::string& message,
                  const std::string& fix);
std::vector<std::string> read_log_tail(const std::string& path, size_t max_lines);
} // namespace UI
