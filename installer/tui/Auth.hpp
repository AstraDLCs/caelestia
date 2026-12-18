#pragma once

#include <string>

namespace Auth {
std::string find_sudo();
bool sudo_cached();
bool verify_password(const std::string& password);
std::string find_askpass();
bool run_sudo_askpass(const std::string& helper, bool create_refusing_helper);
bool pam_has_fprintd();
std::string faillock_warning();
bool authorize_in_terminal();
bool authorize_with_askpass();
bool prepare_without_password();
bool authorize_in_terminal_and_prepare();
bool authorize_with_askpass_and_prepare();
void secure_wipe(std::string& value);
} // namespace Auth
