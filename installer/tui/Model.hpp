#pragma once

#include <map>
#include <string>
#include <vector>

namespace Model {

enum class Action { Install, Update, Uninstall, Exit };

struct ExitCode {
    static constexpr int Ok = 0;
    static constexpr int Usage = 2;
    static constexpr int Prerequisite = 3;
    static constexpr int Auth = 4;
    static constexpr int Cancelled = 5;
    static constexpr int Partial = 6;
    static constexpr int Runtime = 7;
};

std::string action_name(Action action);
bool parse_action(const std::string& value, Action& action);

struct Choice {
    std::string id;
    std::string type; // boolean, select, text
    std::string title;
    std::string help;
    std::string default_value;
    std::string group_id;
    std::string group_title;
    std::vector<std::string> options;
};

struct MenuGroup {
    std::string id;
    std::string title;
    std::string help;
    std::vector<Choice> choices;
};

struct Menu {
    std::vector<MenuGroup> groups;
    std::vector<Choice> flat() const;
    const Choice* find(const std::string& id) const;
};

bool load_menu(const std::string& path, Menu& menu, std::string& error);

struct Answers {
    std::map<std::string, std::string> values;
    std::map<std::string, std::string> baseline;
    std::string preset = "recommended";
    std::string get(const std::string& id) const;
    bool is_true(const std::string& id) const;
    void set(const std::string& id, const std::string& value);
};

void default_answers(const Menu& menu, std::map<std::string, std::string>& answers);
void apply_preset(const Menu& menu, const std::string& preset,
                  std::map<std::string, std::string>& answers);
void normalize_answers(const Menu& menu, std::map<std::string, std::string>& answers);
std::string detect_preset(const Menu& menu, const std::map<std::string, std::string>& answers);
bool validate_answer_values(const Menu& menu, const std::map<std::string, std::string>& answers,
                            std::string& error);

struct RowState {
    bool show = true;
    bool enabled = true;
    std::string reason;
};
RowState row_state(const Choice& choice, const std::map<std::string, std::string>& answers);

struct Finding {
    enum class Level { Info, Warn, Blocker };
    Level level = Level::Info;
    std::string title;
    std::string detail;
    std::string fix;
};

struct Facts {
    std::string distro_id;
    std::string distro_pretty;
    std::string distro_version;
    std::string base_distro;
    std::string arch;
    std::string session_type;
    std::string package_manager;
    bool installed = false;
    bool sddm = false;
    bool root = false;
    bool sudo = false;
    bool network = false;
    bool tty = false;
    long long free_bytes = 0;
    std::vector<std::string> tools_missing;
    std::vector<Finding> findings;

    int blocker_count() const;
    int warning_count() const;
};

Facts detect_facts(const std::string& bundle_dir);
void refresh_findings(Facts& facts);

struct Phase {
    std::string id;
    std::string name;
};

struct Step {
    std::string id;
    std::string name;
    std::string script_path;
    std::string phase;
    std::string status = "PENDING";
    long long duration_ms = 0;
};

const std::vector<Phase>& phases();
std::vector<Step> make_steps();
bool step_is_skipped(const Step& step, const std::map<std::string, std::string>& answers,
                     std::string* reason = nullptr);

struct PlanItem {
    Step step;
    bool included = true;
    std::string reason;
};

struct Plan {
    Action action = Action::Install;
    std::vector<PlanItem> items;
    int run_count = 0;
    int skip_count = 0;
    std::vector<std::string> changed_answers;
    std::vector<std::string> group_summaries;
    std::vector<std::string> lines;
    std::vector<Finding> blockers;
    std::vector<Finding> warnings;
    bool requires_logout = false;
    bool destructive = false;
    bool overwrites_install = false;
    std::string hash;
};

Plan build_plan(Action action, const Menu& menu, const Answers& answers, const Facts& facts,
                bool force);
std::string plan_to_text(const Plan& plan);
std::string plan_to_json(const Plan& plan);

struct StorePaths {
    std::string config_dir;
    std::string answers_file;
    std::string install_env;
    std::string progress_file;
    std::string cache_dir;
    std::string timings_file;
    std::string logs_dir;
    std::string latest_log;
};

StorePaths store_paths();
std::string make_run_id();
void clear_build_cache(const std::string& cache_dir);

struct ProgressStep {
    std::string status = "PENDING";
    long long started_at = 0;
    long long ended_at = 0;
};

struct Progress {
    int schema = 1;
    std::string run_id;
    std::string plan_hash;
    std::string log_path;
    std::string action;
    bool complete = false;
    std::map<std::string, ProgressStep> steps;
    std::map<std::string, std::string> answers;
};

struct RunResult {
    int exit_code = 0;
    int run_count = 0;
    int ok_count = 0;
    int warn_count = 0;
    int failed_count = 0;
    int skipped_count = 0;
    int ignored_count = 0;
    bool cancelled = false;
    bool stopped = false;
    long long elapsed_ms = 0;
    std::string run_id;
    std::string log_path;
    std::string backup_dir;
    std::string failure_summary;
    std::vector<Step> steps;
    std::vector<std::string> failed_steps;
    std::vector<std::string> ignored_steps;
    std::vector<std::string> skipped_steps;
};

bool load_progress(const std::string& path, Progress& progress, std::string& error);
bool save_progress(const std::string& path, const Progress& progress, std::string& error);
bool remove_progress(const std::string& path);

struct Timings {
    std::map<std::string, double> seconds;
};

bool load_timings(const std::string& path, Timings& timings);
bool save_timings(const std::string& path, const Timings& timings, std::string& error);
double estimate_seconds(const Timings& timings, const std::vector<Step>& steps);

bool load_answers_file(const std::string& path, Answers& answers, std::string& error);
bool save_answers_file(const std::string& path, const Answers& answers, std::string& error);
bool write_install_env(const std::string& path, const std::map<std::string, std::string>& answers,
                       std::string& error);
bool file_exists(const std::string& path);

std::string format_duration(double seconds);
std::string trim_copy(const std::string& value);
} // namespace Model
