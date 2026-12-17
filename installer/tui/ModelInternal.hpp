#pragma once

#include <cstdint>
#include <string>
#include <sys/types.h>

#include "json.hpp"

namespace Model::Detail {
bool atomic_write(const std::string& path, const std::string& content, mode_t mode);
std::string json_string(const nlohmann::json& value);
std::string hex64(uint64_t value);
} // namespace Model::Detail
