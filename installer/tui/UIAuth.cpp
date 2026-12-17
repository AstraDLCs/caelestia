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
        UI::error_screen(app, "Cannot gain administrator access",
                         "The installer could not find sudo. Run it as root or install sudo.", "");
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
                          "Touch the reader when prompted. sudo uses pam_fprintd on this system."});
    std::string askpass = Auth::find_askpass();
    if (!askpass.empty())
        routes.push_back({"askpass", "Use askpass helper",
                          "Authorize with " + askpass + "."});
    routes.push_back({"terminal", "Authorize in this terminal",
                      "Leave the installer, run sudo -v in the terminal, then return."});
    routes.push_back({"back", "Back", "Return to the plan."});
    int selected = 0;
    std::string route_error;
    while (!g_quit) {
        refresh_size(app);
        if (!ensure_size(app))
            return false;
        Canvas canvas(app.caps.width, app.caps.height);
        Layout layout = layout_for(app);
        draw_chrome(app, canvas, "AUTH", "Up/Down move   Enter select   Esc back");
        int col_w = std::min(layout.w, layout.wide ? 64 : 56);
        int col_x = centered_x(canvas.width(), col_w);
        int gap = layout.tall ? 2 : 1;
        int block_h = 2 + gap + static_cast<int>(routes.size()) + gap + 2;
        int row = layout.y + std::max(0, (layout.h - block_h) / 2);
        canvas.put(col_x, row++, "Administrator access", Role::Primary, Role::Surface, AttrBold);
        canvas.put(col_x, row++, "Choose how to authorize. The installer stores nothing on disk.",
                   Role::Muted, Role::Surface);
        row += gap;
        for (size_t i = 0; i < routes.size(); ++i) {
            bool active = static_cast<int>(i) == selected;
            draw_choice_row(app, canvas, col_x, row++, col_w, active, routes[i].title);
        }
        row += gap;
        canvas.put_wrapped(col_x + 2, row, col_w - 4, 2,
                           routes[static_cast<size_t>(selected)].help, Role::Muted, Role::Surface);
        if (!route_error.empty())
            canvas.put_wrapped(col_x, canvas.height() - 4, col_w, 2, route_error, Role::Error,
                               Role::Surface);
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
                    Layout layout = layout_for(app);
                    draw_chrome(app, card, "AUTH" + ui_dot(app) + "PASSWORD", "Enter verify   Esc back");
                    int w = std::min(layout.w, 60);
                    int h = 11;
                    int bx = centered_x(card.width(), w);
                    int by = layout.y + std::max(0, (layout.h - h) / 2);
                    card.box(bx, by, w, h, "Administrator password", Role::Rule, Role::Panel,
                             Role::Primary, app.theme.unicode());
                    card.put_wrapped(bx + 2, by + 2, w - 4, 2,
                                     "The installer needs root privileges to install packages and themes.",
                                     Role::Foreground, Role::Panel);
                    card.put(bx + 2, by + 5, "Password", Role::Muted, Role::Panel);
                    std::string masked(password.size(), '*');
                    masked.resize(28, ' ');
                    card.put(bx + 13, by + 5, masked + "_", Role::Primary, Role::Panel);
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
                            Layout verify_layout = layout_for(app);
                            draw_chrome(app, verifying, "AUTH" + ui_dot(app) + "PASSWORD", "Verifying...");
                            int vw = std::min(verify_layout.w, 44);
                            int vx = centered_x(verifying.width(), vw);
                            int vy = verify_layout.y +
                                     std::max(0, (verify_layout.h - 5) / 2);
                            verifying.box(vx, vy, vw, 5, "Checking password", Role::Rule,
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
                            error = "The system accepted the password, but the sudo helper failed to start.";
                            continue;
                        }
                        Auth::secure_wipe(password);
                        ++attempts;
                        error = "Incorrect password (attempt " + std::to_string(attempts) +
                                "). Try again or press Esc to choose another route.";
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
                    Layout wait_layout = layout_for(app);
                    draw_chrome(app, wait, "AUTH" + ui_dot(app) + "FINGERPRINT", "Waiting for the reader...");
                    int ww = std::min(wait_layout.w, 52);
                    int bx = centered_x(wait.width(), ww);
                    int by = wait_layout.y + std::max(0, (wait_layout.h - 5) / 2);
                    wait.box(bx, by, ww, 5, "Fingerprint", Role::Rule, Role::Panel, Role::Primary,
                             app.theme.unicode());
                    wait.put(bx + 2, by + 2, "Touch the fingerprint reader now...", Role::Warn,
                             Role::Panel);
                    blit(app, wait);
                }
                bool ok = Auth::run_sudo_askpass("", true);
                if (ok && Sudo::prepare(""))
                    return true;
                route_error = "Fingerprint authorization failed. Choose another route.";
                continue;
            }
            if (id == "askpass") {
                {
                    Canvas wait(app.caps.width, app.caps.height);
                    Layout wait_layout = layout_for(app);
                    draw_chrome(app, wait, "AUTH" + ui_dot(app) + "ASKPASS", "Waiting for the helper...");
                    int ww = std::min(wait_layout.w, 56);
                    int bx = centered_x(wait.width(), ww);
                    int by = wait_layout.y + std::max(0, (wait_layout.h - 5) / 2);
                    wait.box(bx, by, ww, 5, "Askpass helper", Role::Rule, Role::Panel,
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
                route_error = "Terminal authorization failed. Choose another route.";
                continue;
            }
        }
    }
    return false;
}
} // namespace UI
