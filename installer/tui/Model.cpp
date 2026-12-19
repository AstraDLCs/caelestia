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
#include "ModelInternal.hpp"

namespace Model {
namespace {
uint64_t fnv1a(const std::string& data) {
    uint64_t hash = 1469598103934665603ull;
    for (unsigned char c : data) {
        hash ^= c;
        hash *= 1099511628211ull;
    }
    return hash;
}
} // namespace

using namespace Detail;

std::string action_name(Action action) {
    switch (action) {
    case Action::Install:
        return "install";
    case Action::Update:
        return "update";
    case Action::Uninstall:
        return "uninstall";
    case Action::Exit:
        return "exit";
    }
    return "install";
}

bool parse_action(const std::string& value, Action& action) {
    if (value == "install") {
        action = Action::Install;
        return true;
    }
    if (value == "update") {
        action = Action::Update;
        return true;
    }
    if (value == "uninstall") {
        action = Action::Uninstall;
        return true;
    }
    if (value == "exit") {
        action = Action::Exit;
        return true;
    }
    return false;
}

std::vector<Choice> Menu::flat() const {
    std::vector<Choice> result;
    for (const auto& group : groups)
        for (const auto& choice : group.choices)
            result.push_back(choice);
    return result;
}

const Choice* Menu::find(const std::string& id) const {
    for (const auto& group : groups)
        for (const auto& choice : group.choices)
            if (choice.id == id)
                return &choice;
    return nullptr;
}

bool load_menu(const std::string& path, Menu& menu, std::string& error) {
    menu.groups.clear();
    std::ifstream file(path);
    if (!file.is_open()) {
        error = "could not open " + path;
        return false;
    }
    try {
        nlohmann::json data = nlohmann::json::parse(file);
        if (!data.is_object() || !data.contains("menu") || !data["menu"].is_array()) {
            error = "menu data has no 'menu' array";
            return false;
        }
        std::set<std::string> ids;
        for (const auto& group_json : data["menu"]) {
            if (!group_json.is_object())
                continue;
            std::string type = group_json.value("type", "");
            std::string id = group_json.value("id", "");
            if (type != "submenu" || id.empty())
                continue;
            if (!ids.insert(id).second) {
                error = "duplicate menu id '" + id + "'";
                return false;
            }
            MenuGroup group;
            group.id = id;
            group.title = group_json.value("title", id);
            group.help = group_json.value("help", "");
            if (group_json.contains("items") && group_json["items"].is_array()) {
                for (const auto& item : group_json["items"]) {
                    if (!item.is_object())
                        continue;
                    std::string item_type = item.value("type", "");
                    std::string item_id = item.value("id", "");
                    if (item_type != "boolean" && item_type != "select" && item_type != "text")
                        continue;
                    if (item_id.empty()) {
                        error = "menu item in group '" + id + "' has no id";
                        return false;
                    }
                    if (item_id.rfind("action_", 0) == 0)
                        continue;
                    if (!ids.insert(item_id).second) {
                        error = "duplicate menu id '" + item_id + "'";
                        return false;
                    }
                    Choice choice;
                    choice.id = item_id;
                    choice.type = item_type;
                    choice.title = item.value("title", item_id);
                    choice.help = item.value("help", "");
                    choice.group_id = id;
                    choice.group_title = group.title;
                    if (item_type == "boolean") {
                        choice.default_value = item.value("default", false) ? "true" : "false";
                    } else if (item_type == "select") {
                        if (!item.contains("options") || !item["options"].is_array() ||
                            item["options"].empty()) {
                            error = "select menu item '" + item_id + "' has no options";
                            return false;
                        }
                        for (const auto& option : item["options"]) {
                            if (!option.is_string()) {
                                error = "select menu item '" + item_id +
                                        "' has a non-string option";
                                return false;
                            }
                            choice.options.push_back(option.get<std::string>());
                        }
                        if (choice.options.empty()) {
                            error = "select menu item '" + item_id + "' has no options";
                            return false;
                        }
                        choice.default_value = item.value("default", choice.options.front());
                        if (std::find(choice.options.begin(), choice.options.end(),
                                      choice.default_value) == choice.options.end())
                            choice.default_value = choice.options.front();
                    } else {
                        choice.default_value = item.value("default", "");
                    }
                    group.choices.push_back(choice);
                }
            }
            if (group.choices.empty())
                continue;
            menu.groups.push_back(group);
        }
        if (menu.groups.empty()) {
            error = "menu data contains no choices";
            return false;
        }
        return true;
    } catch (const std::exception& e) {
        error = std::string("menu data could not be parsed: ") + e.what();
        return false;
    }
}

std::string Answers::get(const std::string& id) const {
    auto it = values.find(id);
    return it == values.end() ? "" : it->second;
}

bool Answers::is_true(const std::string& id) const {
    return get(id) == "true";
}

void Answers::set(const std::string& id, const std::string& value) {
    values[id] = value;
}

void default_answers(const Menu& menu, std::map<std::string, std::string>& answers) {
    answers.clear();
    for (const auto& choice : menu.flat()) {
        if (choice.type == "boolean")
            answers[choice.id] = choice.default_value == "false" ? "false" : "true";
        else if (choice.type == "select")
            answers[choice.id] =
                choice.default_value.empty() ? choice.options.front() : choice.default_value;
        else
            answers[choice.id] = choice.default_value;
    }
    normalize_answers(menu, answers);
}

void apply_preset(const Menu& menu, const std::string& preset,
                  std::map<std::string, std::string>& answers) {
    default_answers(menu, answers);
    if (preset != "minimal")
        return;
    static const std::set<std::string> off = {
        "INSTALL_FISH",        "INSTALL_ZSH",     "INSTALL_PAPIRUS",  "INSTALL_DARKLY",
        "INSTALL_KVANTUM",
        "INSTALL_THUNAR",      "INSTALL_VSCODE",  "INSTALL_ZED",      "INSTALL_SPICETIFY",
        "INSTALL_DISCORD",     "INSTALL_TODOIST", "INSTALL_FIREFOX_THEME",
        "APPLY_DARKLY",        "APPLY_FONTS",     "APPLY_LOCKSCREEN", "INSTALL_SDDM",
    };
    for (auto& [id, value] : answers) {
        if (off.count(id)) {
            value = "false";
        } else if (id == "DEFAULT_SHELL") {
            value = "bash";
        } else if (id == "SKIP_SYSTEM_UPDATE") {
            value = "true";
        } else if (id == "REMOVE_CACHE") {
            value = "false";
        }
    }
    normalize_answers(menu, answers);
}

void normalize_answers(const Menu& menu, std::map<std::string, std::string>& answers) {
    const Choice* shell = menu.find("DEFAULT_SHELL");
    if (shell) {
        std::string value = answers.count("DEFAULT_SHELL") ? answers["DEFAULT_SHELL"] : "zsh";
        if (std::find(shell->options.begin(), shell->options.end(), value) == shell->options.end())
            value = shell->default_value;
        answers["DEFAULT_SHELL"] = value;
        answers["INSTALL_FISH"] = value == "fish" ? "true" : "false";
        answers["INSTALL_ZSH"] = value == "zsh" ? "true" : "false";
    }
    const Choice* sddm = menu.find("SDDM_THEME_VARIANT");
    if (sddm && answers.count("SDDM_THEME_VARIANT")) {
        if (std::find(sddm->options.begin(), sddm->options.end(), answers["SDDM_THEME_VARIANT"]) ==
            sddm->options.end())
            answers["SDDM_THEME_VARIANT"] = sddm->default_value;
    }
}

std::string detect_preset(const Menu& menu, const std::map<std::string, std::string>& answers) {
    for (const char* preset : {"recommended", "minimal"}) {
        std::map<std::string, std::string> expected;
        apply_preset(menu, preset, expected);
        if (expected == answers)
            return preset;
    }
    return "custom";
}

bool validate_answer_values(const Menu& menu, const std::map<std::string, std::string>& answers,
                            std::string& error) {
    for (const auto& [id, value] : answers) {
        const Choice* choice = menu.find(id);
        if (!choice) {
            error = "unknown answer id '" + id + "'";
            return false;
        }
        if (choice->type == "boolean") {
            if (value != "true" && value != "false") {
                error = "answer '" + id + "' must be true or false";
                return false;
            }
        } else if (choice->type == "select") {
            if (std::find(choice->options.begin(), choice->options.end(), value) ==
                choice->options.end()) {
                error = "answer '" + id + "' has invalid value '" + value + "' (expected " +
                        [&]() {
                            std::string joined;
                            for (size_t i = 0; i < choice->options.size(); ++i) {
                                if (i)
                                    joined += ", ";
                                joined += choice->options[i];
                            }
                            return joined;
                        }() +
                        ")";
                return false;
            }
        }
    }
    return true;
}

RowState row_state(const Choice& choice, const std::map<std::string, std::string>& answers) {
    RowState state;
    if (choice.id == "INSTALL_FISH" || choice.id == "INSTALL_ZSH") {
        state.show = false;
        return state;
    }
    if (choice.id == "SDDM_THEME_VARIANT") {
        auto it = answers.find("INSTALL_SDDM");
        bool sddm_on = it != answers.end() && it->second == "true";
        if (!sddm_on) {
            state.enabled = false;
            state.reason = "SDDM theme is off";
        }
    }
    return state;
}

const std::vector<Phase>& phases() {
    static const std::vector<Phase> value = {
        {"prepare", "Prepare"},
        {"packages", "Packages"},
        {"configure", "Configure"},
        {"build", "Build"},
        {"finalize", "Finalize"},
    };
    return value;
}

std::vector<Step> make_steps() {
    return {
        {"system-update", "Update system", "scripts/00a-system-update.sh", "prepare", "PENDING", 0},
        {"prereqs", "Ensure prerequisites", "scripts/01-ensure-prereqs.sh", "prepare", "PENDING", 0},
        {"submodules", "Update submodules", "scripts/02a-submodules.sh", "prepare", "PENDING", 0},
        {"backup", "Back up current setup", "scripts/00-backup-themes.sh", "prepare", "PENDING", 0},
        {"packages", "Install packages", "scripts/02-all-packages.sh", "packages", "PENDING", 0},
        {"python-tooling", "Set up Python tooling and matugen", "scripts/02-packages.sh", "packages",
         "PENDING", 0},
        {"deploy-configs", "Deploy config files", "scripts/03-deploy-configs.sh", "configure",
         "PENDING", 0},
        {"wallpapers", "Download wallpapers", "scripts/03a-wallpapers.sh", "configure", "PENDING",
         0},
        {"kde-theme", "Apply KDE theme", "scripts/04-deploy-kde.sh", "configure", "PENDING", 0},
        {"window-rules", "Apply window rules", "scripts/04a-window-rules.sh", "configure",
         "PENDING", 0},
        {"sddm", "Install SDDM theme", "scripts/05-sddm-theme.sh", "configure", "PENDING", 0},
        {"services", "Enable system services", "scripts/06-services.sh", "configure", "PENDING",
         0},
        {"kde-apps", "Configure KDE applications", "scripts/07-kde-apps.sh", "configure",
         "PENDING", 0},
        {"shell-build", "Build Caelestia shell", "scripts/08-build-shell.sh", "build", "PENDING",
         0},
        {"tweaks", "Apply system tweaks", "scripts/09-system-tweaks.sh", "finalize", "PENDING", 0},
        {"autostart", "Create autostart entries", "scripts/10-autostart.sh", "finalize", "PENDING",
         0},
        {"optional-apps", "Install optional components", "scripts/11-optional-apps.sh", "finalize",
         "PENDING", 0},
    };
}

bool step_is_skipped(const Step& step, const std::map<std::string, std::string>& answers,
                     std::string* reason) {
    std::string skip_reason = StepPolicy::skip_reason(step.name, answers);
    if (reason)
        *reason = skip_reason;
    return !skip_reason.empty();
}

Plan build_plan(Action action, const Menu& menu, const Answers& answers, const Facts& facts,
                bool force) {
    Plan plan;
    plan.action = action;
    plan.requires_logout = action == Action::Install || action == Action::Update;
    plan.overwrites_install = action == Action::Install && facts.installed;
    plan.destructive = action == Action::Uninstall || plan.overwrites_install;

    for (const auto& finding : facts.findings) {
        if (finding.level == Finding::Level::Blocker)
            plan.blockers.push_back(finding);
        else if (finding.level == Finding::Level::Warn)
            plan.warnings.push_back(finding);
    }

    if (action == Action::Install) {
        auto steps = make_steps();
        for (auto& step : steps) {
            PlanItem item;
            item.step = step;
            std::string reason;
            if (step_is_skipped(step, answers.values, &reason)) {
                item.included = false;
                item.reason = reason.empty() ? "switched off" : reason;
                ++plan.skip_count;
            } else {
                item.included = true;
                ++plan.run_count;
            }
            plan.items.push_back(item);
        }
    } else if (action == Action::Update || action == Action::Uninstall) {
        PlanItem item;
        item.step.id = action == Action::Update ? "update" : "uninstall";
        item.step.name = action == Action::Update ? "Update Caelestia" : "Uninstall Caelestia";
        item.step.script_path = action == Action::Update ? "update.sh" : "uninstall.sh";
        item.step.phase = "finalize";
        item.included = true;
        plan.items.push_back(item);
        plan.run_count = 1;
    }

    std::set<std::string> hidden = {"INSTALL_FISH", "INSTALL_ZSH"};
    for (const auto& choice : menu.flat()) {
        if (choice.type == "action" || hidden.count(choice.id))
            continue;
        RowState state = row_state(choice, answers.values);
        if (!state.show || !state.enabled)
            continue;
        std::string current = answers.get(choice.id);
        auto base_it = answers.baseline.find(choice.id);
        std::string baseline = base_it != answers.baseline.end() ? base_it->second : choice.default_value;
        if (current != baseline) {
            if (choice.type == "boolean") {
                plan.changed_answers.push_back(choice.title + ": " +
                                               (current == "true" ? "on" : "off"));
            } else {
                plan.changed_answers.push_back(choice.title + ": " + current);
            }
        }
    }

    for (const auto& group : menu.groups) {
        std::vector<std::string> on;
        for (const auto& choice : group.choices) {
            RowState state = row_state(choice, answers.values);
            if (!state.show || !state.enabled)
                continue;
            if (choice.type == "boolean") {
                if (answers.get(choice.id) == "true")
                    on.push_back(choice.title);
            } else if (choice.type == "select") {
                on.push_back(choice.title + " = " + answers.get(choice.id));
            } else {
                on.push_back(choice.title + " = " + answers.get(choice.id));
            }
        }
        std::string summary = group.title + ": ";
        if (on.empty()) {
            summary += "none";
        } else {
            for (size_t i = 0; i < on.size(); ++i) {
                if (i)
                    summary += ", ";
                summary += on[i];
            }
        }
        plan.group_summaries.push_back(summary);
    }

    plan.lines.push_back(std::string("Action: ") + action_name(action));
    if (action == Action::Install) {
        plan.lines.push_back("Steps: " + std::to_string(plan.run_count) + " to run, " +
                             std::to_string(plan.skip_count) + " skipped");
    }
    if (plan.overwrites_install)
        plan.lines.push_back("This install overwrites the existing Caelestia setup.");
    plan.lines.push_back("Changes from defaults: " +
                         (plan.changed_answers.empty()
                              ? std::string("none")
                              : std::to_string(plan.changed_answers.size())));
    for (const auto& line : plan.changed_answers)
        plan.lines.push_back("  - " + line);
    for (const auto& line : plan.group_summaries)
        plan.lines.push_back("  " + line);
    if (action == Action::Install) {
        bool backup = false;
        for (const auto& item : plan.items)
            if (item.included && item.step.id == "backup")
                backup = true;
        plan.lines.push_back(backup
                                 ? "The installer backs up your KDE configuration first."
                                 : "The backup step is off; the installer skips saving KDE configuration.");
        plan.lines.push_back("The installer keeps logs in its cache directory.");
    }
    if (plan.requires_logout)
        plan.lines.push_back("Log out and back in to activate the new session.");

    std::ostringstream hash_input;
    hash_input << action_name(action) << "|";
    for (const auto& item : plan.items)
        hash_input << item.step.id << ':' << (item.included ? "1" : "0") << ';';
    hash_input << "|";
    for (const auto& [id, value] : answers.values)
        hash_input << id << '=' << value << ';';
    plan.hash = hex64(fnv1a(hash_input.str()));

    (void)force; // blockers stay visible; the caller decides whether --force overrides them
    return plan;
}

std::string plan_to_text(const Plan& plan) {
    std::ostringstream out;
    for (const auto& line : plan.lines)
        out << line << "\n";
    if (!plan.blockers.empty()) {
        out << "\nBlockers:\n";
        for (const auto& finding : plan.blockers)
            out << "  ! " << finding.title << ": " << finding.detail << " (" << finding.fix << ")\n";
    }
    if (!plan.warnings.empty()) {
        out << "\nWarnings:\n";
        for (const auto& finding : plan.warnings)
            out << "  * " << finding.title << ": " << finding.detail << "\n";
    }
    if (plan.action == Action::Install) {
        out << "\nSteps:\n";
        for (const auto& item : plan.items) {
            out << "  [" << (item.included ? "x" : " ") << "] " << item.step.name;
            if (!item.included)
                out << " (skipped: " << item.reason << ")";
            out << "\n";
        }
    }
    return out.str();
}

std::string plan_to_json(const Plan& plan) {
    nlohmann::json data;
    data["action"] = action_name(plan.action);
    data["hash"] = plan.hash;
    data["run_count"] = plan.run_count;
    data["skip_count"] = plan.skip_count;
    data["requires_logout"] = plan.requires_logout;
    data["destructive"] = plan.destructive;
    data["changed_answers"] = plan.changed_answers;
    data["group_summaries"] = plan.group_summaries;
    data["lines"] = plan.lines;
    data["steps"] = nlohmann::json::array();
    for (const auto& item : plan.items) {
        data["steps"].push_back({{"id", item.step.id},
                                 {"name", item.step.name},
                                 {"included", item.included},
                                 {"reason", item.reason}});
    }
    data["blockers"] = nlohmann::json::array();
    for (const auto& finding : plan.blockers)
        data["blockers"].push_back(
            {{"title", finding.title}, {"detail", finding.detail}, {"fix", finding.fix}});
    data["warnings"] = nlohmann::json::array();
    for (const auto& finding : plan.warnings)
        data["warnings"].push_back(
            {{"title", finding.title}, {"detail", finding.detail}, {"fix", finding.fix}});
    return data.dump();
}
} // namespace Model
