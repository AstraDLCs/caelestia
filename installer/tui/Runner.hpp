#pragma once

#include "Model.hpp"

#include <map>
#include <string>

struct AppContext;

namespace Runner {
struct RunOptions {
    bool interactive = true;
    bool demo = false;
    bool json = false;
    bool plain = false;
    bool resume = false;
    bool no_resume = false;
    std::string run_id;
    std::string log_path;
    std::string plan_hash;
    std::map<std::string, std::string> answers;
    std::string bundle_dir;
};

Model::RunResult execute(AppContext& app, const Model::Plan& plan, const RunOptions& options);
} // namespace Runner
