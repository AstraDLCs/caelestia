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

namespace Model::Detail {
bool atomic_write(const std::string& path, const std::string& content, mode_t mode) {
    std::error_code ec;
    fs::path target(path);
    if (target.has_parent_path())
        fs::create_directories(target.parent_path(), ec);
    std::string tmp = path + ".tmp." + std::to_string(static_cast<long long>(getpid()));
    bool written = false;
    {
        std::ofstream file(tmp, std::ios::binary | std::ios::trunc);
        if (!file)
            return false;
        file.write(content.data(), static_cast<std::streamsize>(content.size()));
        file.close();
        written = !file.fail();
    }
    if (!written || chmod(tmp.c_str(), mode) != 0) {
        fs::remove(tmp, ec);
        return false;
    }
    fs::rename(tmp, target, ec);
    if (ec) {
        fs::remove(tmp, ec);
        return false;
    }
    return true;
}

std::string json_string(const nlohmann::json& value) {
    if (value.is_string())
        return value.get<std::string>();
    if (value.is_boolean())
        return value.get<bool>() ? "true" : "false";
    if (value.is_number_integer())
        return std::to_string(value.get<long long>());
    if (value.is_number())
        return std::to_string(value.get<double>());
    return "";
}

std::string hex64(uint64_t value) {
    char buf[17];
    std::snprintf(buf, sizeof(buf), "%016llx", static_cast<unsigned long long>(value));
    return buf;
}
} // namespace Model::Detail

namespace Model {
using namespace Detail;

StorePaths store_paths() {
    StorePaths paths;
    paths.config_dir = xdg_config_home() + "/caelestia-kde";
    paths.answers_file = paths.config_dir + "/answers.json";
    paths.install_env = paths.config_dir + "/install.env";
    paths.progress_file = paths.config_dir + "/progress.json";
    paths.cache_dir = xdg_cache_dir();
    paths.timings_file = paths.cache_dir + "/timings.json";
    paths.logs_dir = paths.cache_dir + "/logs";
    paths.latest_log = paths.cache_dir + "/latest.log";
    return paths;
}

std::string make_run_id() {
    std::time_t now = std::time(nullptr);
    std::tm tm {};
    localtime_r(&now, &tm);
    char buf[64];
    std::snprintf(buf, sizeof(buf), "%04d%02d%02d-%02d%02d%02d-%d", tm.tm_year + 1900,
                  tm.tm_mon + 1, tm.tm_mday, tm.tm_hour, tm.tm_min, tm.tm_sec,
                  static_cast<int>(getpid()));
    return buf;
}

void clear_build_cache(const std::string& cache_dir) {
    std::error_code ec;
    for (const char* name : {"makepkg-build", "makepkg-packages", "makepkg-sources",
                             "makepkg-srcpackages"})
        fs::remove_all(cache_dir + "/" + name, ec);
    fs::remove(cache_dir + "/failed_steps.txt", ec);
    fs::remove(cache_dir + "/failed_packages.txt", ec);
}

bool load_progress(const std::string& path, Progress& progress, std::string& error) {
    std::ifstream file(path);
    if (!file.is_open()) {
        error = "could not open progress file";
        return false;
    }
    try {
        auto data = nlohmann::json::parse(file);
        if (!data.is_object() || data.value("schema", 0) != 1) {
            error = "unsupported progress file schema";
            return false;
        }
        progress = Progress();
        progress.schema = 1;
        progress.run_id = json_string(data.value("run_id", nlohmann::json("")));
        progress.plan_hash = json_string(data.value("plan_hash", nlohmann::json("")));
        progress.log_path = json_string(data.value("log_path", nlohmann::json("")));
        progress.action = json_string(data.value("action", nlohmann::json("")));
        progress.complete = data.value("complete", false);
        if (data.contains("steps") && data["steps"].is_object()) {
            for (auto it = data["steps"].begin(); it != data["steps"].end(); ++it) {
                ProgressStep step;
                step.status = it.value().value("status", "PENDING");
                step.started_at = it.value().value("started_at", 0LL);
                step.ended_at = it.value().value("ended_at", 0LL);
                progress.steps[it.key()] = step;
            }
        }
        if (data.contains("answers") && data["answers"].is_object()) {
            for (auto it = data["answers"].begin(); it != data["answers"].end(); ++it)
                progress.answers[it.key()] = json_string(it.value());
        }
        return true;
    } catch (const std::exception& e) {
        error = e.what();
        return false;
    }
}

bool save_progress(const std::string& path, const Progress& progress, std::string& error) {
    nlohmann::json data;
    data["schema"] = 1;
    data["run_id"] = progress.run_id;
    data["plan_hash"] = progress.plan_hash;
    data["log_path"] = progress.log_path;
    data["action"] = progress.action;
    data["complete"] = progress.complete;
    data["steps"] = nlohmann::json::object();
    for (const auto& [id, step] : progress.steps)
        data["steps"][id] = {{"status", step.status},
                             {"started_at", step.started_at},
                             {"ended_at", step.ended_at}};
    data["answers"] = progress.answers;
    if (!atomic_write(path, data.dump(2) + "\n", 0600)) {
        error = "could not write " + path;
        return false;
    }
    return true;
}

bool remove_progress(const std::string& path) {
    std::error_code ec;
    return fs::remove(path, ec);
}

bool load_timings(const std::string& path, Timings& timings) {
    timings = Timings();
    std::ifstream file(path);
    if (!file.is_open())
        return false;
    try {
        auto data = nlohmann::json::parse(file);
        if (!data.is_object() || data.value("schema", 0) != 1)
            return false;
        if (data.contains("seconds") && data["seconds"].is_object()) {
            for (auto it = data["seconds"].begin(); it != data["seconds"].end(); ++it)
                if (it.value().is_number())
                    timings.seconds[it.key()] = it.value().get<double>();
        }
        return true;
    } catch (...) {
        return false;
    }
}

bool save_timings(const std::string& path, const Timings& timings, std::string& error) {
    nlohmann::json data;
    data["schema"] = 1;
    data["seconds"] = nlohmann::json::object();
    for (const auto& [id, seconds] : timings.seconds)
        data["seconds"][id] = seconds;
    if (!atomic_write(path, data.dump(2) + "\n", 0600)) {
        error = "could not write " + path;
        return false;
    }
    return true;
}

double estimate_seconds(const Timings& timings, const std::vector<Step>& steps) {
    double total = 0.0;
    for (const auto& step : steps) {
        auto it = timings.seconds.find(step.id);
        if (it != timings.seconds.end() && it->second > 0)
            total += it->second;
    }
    return total;
}

bool load_answers_file(const std::string& path, Answers& answers, std::string& error) {
    std::ifstream file(path);
    if (!file.is_open()) {
        error = "could not open " + path;
        return false;
    }
    try {
        auto data = nlohmann::json::parse(file);
        if (!data.is_object() || data.value("schema", 0) != 1) {
            error = "unsupported answers file schema";
            return false;
        }
        Answers loaded;
        loaded.preset = data.value("preset", "recommended");
        if (data.contains("answers") && data["answers"].is_object()) {
            for (auto it = data["answers"].begin(); it != data["answers"].end(); ++it)
                loaded.values[it.key()] = json_string(it.value());
        }
        if (data.contains("baseline") && data["baseline"].is_object()) {
            for (auto it = data["baseline"].begin(); it != data["baseline"].end(); ++it)
                loaded.baseline[it.key()] = json_string(it.value());
        }
        if (loaded.values.empty()) {
            error = "answers file contains no answers";
            return false;
        }
        answers = std::move(loaded);
        return true;
    } catch (const std::exception& e) {
        error = e.what();
        return false;
    }
}

bool save_answers_file(const std::string& path, const Answers& answers, std::string& error) {
    nlohmann::json data;
    data["schema"] = 1;
    data["preset"] = answers.preset;
    data["answers"] = answers.values;
    data["baseline"] = answers.baseline;
    if (!atomic_write(path, data.dump(2) + "\n", 0600)) {
        error = "could not write " + path;
        return false;
    }
    return true;
}

bool write_install_env(const std::string& path, const std::map<std::string, std::string>& answers,
                       std::string& error) {
    std::ostringstream out;
    for (const auto& [key, value] : answers) {
        if (key.empty())
            continue;
        bool valid = (key[0] == '_') || (key[0] >= 'a' && key[0] <= 'z') ||
                     (key[0] >= 'A' && key[0] <= 'Z');
        for (char c : key)
            if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
                  (c >= '0' && c <= '9') || c == '_'))
                valid = false;
        if (!valid)
            continue;
        out << key << "='";
        for (char c : value) {
            if (c == '\'')
                out << "'\\''";
            else
                out << c;
        }
        out << "'\n";
    }
    if (!atomic_write(path, out.str(), 0600)) {
        error = "could not write " + path;
        return false;
    }
    return true;
}

bool file_exists(const std::string& path) {
    std::error_code ec;
    return fs::exists(path, ec);
}

std::string format_duration(double seconds) {
    if (seconds < 0)
        seconds = 0;
    long total = static_cast<long>(seconds + 0.5);
    long hours = total / 3600;
    long minutes = (total % 3600) / 60;
    long secs = total % 60;
    char buf[64];
    if (hours > 0)
        std::snprintf(buf, sizeof(buf), "%ldh %02ldm", hours, minutes);
    else if (minutes > 0)
        std::snprintf(buf, sizeof(buf), "%ldm %02lds", minutes, secs);
    else
        std::snprintf(buf, sizeof(buf), "%lds", secs);
    return buf;
}

std::string trim_copy(const std::string& value) {
    size_t begin = value.find_first_not_of(" \t\r\n");
    if (begin == std::string::npos)
        return "";
    size_t end = value.find_last_not_of(" \t\r\n");
    return value.substr(begin, end - begin + 1);
}
} // namespace Model
