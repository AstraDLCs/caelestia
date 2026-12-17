#pragma once

#include <map>
#include <string>

namespace StepPolicy {
// Returns an empty string when the step should run, otherwise the reason it is skipped.
std::string skip_reason(const std::string &step_name,
                        const std::map<std::string, std::string> &answers);
bool is_skipped(const std::string &step_name,
                const std::map<std::string, std::string> &answers);
} // namespace StepPolicy
