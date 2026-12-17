#include "UIInternal.hpp"
#include "Auth.hpp"
#include "Canvas.hpp"
#include "Globals.hpp"
#include "Input.hpp"
#include "Model.hpp"
#include "Sudo.hpp"
#include "Term.hpp"
#include "Theme.hpp"

#include <algorithm>
#include <cerrno>
#include <chrono>
#include <csignal>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <poll.h>
#include <sstream>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

namespace UI {
using namespace Detail;

bool auth_screen(AppContext& app) {
    if (Auth::prepare_without_password())
        return true;
    if (Auth::find_sudo().empty()) {
        UI::error_screen(app, "Cannot elevate privileges",
                         "sudo was not found. Run the installer as root or install sudo.", "");
        return false;
    }
    struct Route {
        std::string id;
        std::string title;
        std::string help;
    };
    std::vector<Route> routes;
    routes.push_back({"password", "Password", "Type your administrator password in this window."});
    if (Auth::pam_has_fprintd())
        routes.push_back({"fingerprint", "Fingerprint reader",
                          "Touch the reader when prompted. Only offered because sudo uses pam_fprintd."});
    std::string askpass = Auth::find_askpass();
    if (!askpass.empty())
        routes.push_back({"askpass", "Use askpass helper",
                          "Authorize with " + askpass + "."});
    routes.push_back({"terminal", "Authorize in this terminal",
                      "Temporarily return to the terminal and run sudo -v, then come back."});
    routes.push_back({"back", "Back", "Return to the plan."});
    int selected = 0;
    std::string route_error;
    while (!g_quit) {
        refresh_size(app);
        if (!ensure_size(app))
            return false;
        Canvas canvas(app.caps.width, app.caps.height);
        draw_chrome(app, canvas, "AUTH", "Up/Down move   Enter select   Esc back");
        int x = 4;
        int row = 3;
        canvas.put(x, row++, "Administrator access is needed to install packages and themes.",
                   Role::Primary, Role::Surface, AttrBold);
        canvas.put(x, row++, "Choose how to authorize. No password is stored on disk.",
                   Role::Muted, Role::Surface);
        row++;
        for (size_t i = 0; i < routes.size(); ++i) {
            bool active = static_cast<int>(i) == selected;
            std::string line = (active ? app.theme.glyph("arrow") : " ") + " " + routes[i].title;
            canvas.put(x + 1, row++, line, active ? Role::Primary : Role::Foreground, Role::Surface,
                       active ? AttrBold : AttrNone);
        }
        row++;
        canvas.put_wrapped(x + 1, row, canvas.width() - x - 6, 3,
                           routes[static_cast<size_t>(selected)].help, Role::Secondary,
                           Role::Surface);
        if (!route_error.empty()) {
            int err_y = canvas.height() - 7;
            canvas.put_wrapped(x, err_y, canvas.width() - x - 4, 2, route_error, Role::Error,
                               Role::Surface);
        }
        blit(app, canvas);
        std::string key = normalize_key(app, Input::wait_key());
        if (key.empty())
            continue;
        if (key == "KEY_up" || key == "k")
            selected = std::max(0, selected - 1);
        else if (key == "KEY_down" || key == "j")
            selected = std::min(static_cast<int>(routes.size()) - 1, selected + 1);
        else if (key.size() == 1 && key[0] >= '1' && key[0] <= '9') {
            int idx = key[0] - '1';
            if (idx < static_cast<int>(routes.size()))
                selected = idx;
        } else if (key == "escape" || key == "ctrl_c" || key == "signal_interrupt") {
            return false;
        } else if (key == "enter" || key == " ") {
            const std::string& id = routes[static_cast<size_t>(selected)].id;
            if (id == "back")
                return false;
            if (id == "password") {
                std::string password;
                std::string error;
                int attempts = 0;
                bool back = false;
                while (!g_quit && !back) {
                    refresh_size(app);
                    if (!ensure_size(app))
                        return false;
                    Canvas card(app.caps.width, app.caps.height);
                    draw_chrome(app, card, "AUTH · PASSWORD", "Enter verify   Esc back");
                    int w = 64;
                    int h = 11;
                    int bx = (card.width() - w) / 2;
                    int by = (card.height() - h) / 2;
                    card.box(bx, by, w, h, "ADMINISTRATOR PASSWORD", Role::Accent, Role::Panel,
                             Role::Primary, app.theme.unicode());
                    card.put_wrapped(bx + 2, by + 2, w - 4, 2,
                                     "Root privileges are required to install packages and themes.",
                                     Role::Foreground, Role::Panel);
                    card.put(bx + 2, by + 5, "Password: ", Role::Primary, Role::Panel, AttrBold);
                    std::string masked(password.size(), '*');
                    masked.resize(30, ' ');
                    card.put(bx + 12, by + 5, masked, Role::Foreground, Role::Panel);
                    if (!error.empty())
                        card.put_wrapped(bx + 2, by + 7, w - 4, 2, error, Role::Error, Role::Panel);
                    std::string lock = Auth::faillock_warning();
                    if (!lock.empty())
                        card.put_wrapped(bx + 2, by + h - 3, w - 4, 1, lock, Role::Warn, Role::Panel);
                    blit(app, card);
                    std::string pkey = Input::wait_key();
                    if (pkey.empty()) {
                        if (g_resized.exchange(false))
                            refresh_size(app);
                        continue;
                    }
                    if (pkey == "ctrl_z") {
                        Term::suspend();
                        refresh_size(app);
                        continue;
                    }
                    if (pkey == "ctrl_l") {
                        refresh_size(app);
                        continue;
                    }
                    if (pkey == "escape" || pkey == "ctrl_c") {
                        back = true;
                        break;
                    }
                    if (pkey == "backspace" || pkey == "delete") {
                        Input::pop_last_utf8(password);
                        error.clear();
                        continue;
                    }
                    if (pkey == "enter") {
                        if (password.empty())
                            continue;
                        {
                            Canvas verifying(app.caps.width, app.caps.height);
                            draw_chrome(app, verifying, "AUTH · PASSWORD", "Verifying...");
                            int vx = (verifying.width() - 44) / 2;
                            int vy = verifying.height() / 2;
                            verifying.box(vx, vy, 44, 5, "CHECKING PASSWORD", Role::Accent,
                                          Role::Panel, Role::Primary, app.theme.unicode());
                            verifying.put(vx + 2, vy + 2, "Verifying administrator password...",
                                          Role::Warn, Role::Panel);
                            blit(app, verifying);
                        }
                        bool ok = Auth::verify_password(password);
                        if (ok) {
                            bool prepared = Sudo::prepare(password);
                            Auth::secure_wipe(password);
                            if (prepared)
                                return true;
                            error = "Password was accepted but the secure sudo helper could not start.";
                            continue;
                        }
                        Auth::secure_wipe(password);
                        ++attempts;
                        error = "Incorrect password (attempt " + std::to_string(attempts) +
                                "). You can try again or press Esc for another route.";
                        continue;
                    }
                    if (pkey.rfind("paste:", 0) == 0) {
                        for (char c : pkey.substr(6))
                            if (static_cast<unsigned char>(c) >= 32 &&
                                static_cast<unsigned char>(c) != 127)
                                password += c;
                        error.clear();
                        continue;
                    }
                    if (Input::is_text_input(pkey)) {
                        password += pkey;
                        error.clear();
                    }
                }
                Auth::secure_wipe(password);
                if (back)
                    route_error.clear();
                continue;
            }
            if (id == "fingerprint") {
                {
                    Canvas wait(app.caps.width, app.caps.height);
                    draw_chrome(app, wait, "AUTH · FINGERPRINT", "Waiting for the reader...");
                    int bx = (wait.width() - 52) / 2;
                    int by = wait.height() / 2 - 2;
                    wait.box(bx, by, 52, 5, "FINGERPRINT", Role::Accent, Role::Panel, Role::Primary,
                             app.theme.unicode());
                    wait.put(bx + 2, by + 2, "Touch the fingerprint reader now...", Role::Warn,
                             Role::Panel);
                    blit(app, wait);
                }
                bool ok = Auth::run_sudo_askpass("", true);
                if (ok && Sudo::prepare(""))
                    return true;
                route_error = "Fingerprint authorization did not complete. Choose another route.";
                continue;
            }
            if (id == "askpass") {
                {
                    Canvas wait(app.caps.width, app.caps.height);
                    draw_chrome(app, wait, "AUTH · ASKPASS", "Waiting for the helper...");
                    int bx = (wait.width() - 56) / 2;
                    int by = wait.height() / 2 - 2;
                    wait.box(bx, by, 56, 5, "ASKPASS HELPER", Role::Accent, Role::Panel,
                             Role::Primary, app.theme.unicode());
                    wait.put(bx + 2, by + 2, "Waiting for the askpass helper to authorize...",
                             Role::Warn, Role::Panel);
                    blit(app, wait);
                }
                bool ok = Auth::run_sudo_askpass(askpass, false);
                if (ok && Sudo::prepare(""))
                    return true;
                route_error = "The askpass helper did not authorize sudo. Choose another route.";
                continue;
            }
            if (id == "terminal") {
                Term::restore();
                std::cout << "\nAuthorize sudo in this terminal (sudo -v), then return to the installer.\n"
                          << std::flush;
                bool ok = Auth::authorize_in_terminal();
                Term::init(true);
                refresh_size(app);
                if (ok && Sudo::prepare(""))
                    return true;
                route_error = "Terminal authorization did not complete. Choose another route.";
                continue;
            }
        }
    }
    return false;
}
} // namespace UI
