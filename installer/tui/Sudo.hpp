#pragma once
#include <string>

namespace Sudo {
    bool prepare(const std::string& password);
    void cleanup();
    int shim_main(const char* socket_path, int argc, char** argv);
    std::string step_token();
    std::string trusted_dir();
}
