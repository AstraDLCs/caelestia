#pragma once

#include "Model.hpp"

#include <ostream>
#include <string>
#include <vector>

struct CliOptions {
    Model::Action action = Model::Action::Install;
    bool action_set = false;
    std::string preset = "recommended";
    bool preset_set = false;
    std::vector<std::string> set_values;
    std::string config_file;
    std::string save_config_file;
    std::string log_file;
    std::string bundle_dir;
    bool yes = false;
    bool no_input = false;
    bool dry_run = false;
    bool demo = false;
    bool json = false;
    bool plain = false;
    bool no_color = false;
    int glyph_pref = 0; // 0 auto, 1 ascii, 2 unicode
    int style_pref = 0; // 0 auto, 1 basic, 2 rich
    bool debug = false;
    bool resume = false;
    bool no_resume = false;
    bool force = false;
    bool help = false;
    bool version = false;

    bool force_non_interactive() const {
        return json || plain || no_input || yes;
    }
};

bool parse_cli(int argc, char** argv, CliOptions& options, std::string& error);
void print_help(std::ostream& out);
std::string read_version(const std::string& bundle_dir);
