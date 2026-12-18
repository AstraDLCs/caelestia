<div align="center">

<img src="assets/animatedlogo.svg" width="88" alt="Caelestia logo" />

# Caelestia

A desktop shell for KDE Plasma 6

[![Release](https://img.shields.io/github/v/release/caelestia-kde/caelestia?style=for-the-badge&labelColor=101418)](https://github.com/caelestia-kde/caelestia/releases)
[![Build](https://img.shields.io/github/actions/workflow/status/caelestia-kde/caelestia/validate.yml?branch=dev&style=for-the-badge&label=build&labelColor=101418)](https://github.com/caelestia-kde/caelestia/actions/workflows/validate.yml)
[![License](https://img.shields.io/badge/license-GPL--3.0--or--later-9bd0cc?style=for-the-badge&labelColor=101418)](LICENSE)
[![Discord](https://img.shields.io/badge/Discord-5865F2?logo=discord&logoColor=white&style=for-the-badge&labelColor=101418)](https://discord.gg/qTkpHrHp5H)

</div>

<!-- markdownlint-disable-next-line MD034 -- a bare URL is what GitHub turns into an inline video player -->
https://github.com/user-attachments/assets/38b24e7f-fdd9-43db-872b-8c0ac23a44fd

The port started from [caelestia-dots/shell](https://github.com/caelestia-dots/shell), the Hyprland shell by [@soramanew](https://github.com/soramanew).

Lead Developers:
[ladybug-me](https://github.com/ladybug-me), [0xSolanaceae](https://github.com/0xSolanaceae)

> [!IMPORTANT]
> Report problems with the KDE port in this repo. This is an unofficial port, so the Hyprland folks can't help you.

## What's included

- A bar with workspaces, tray icons, media controls, weather, clock and power menu, plus a dock that magnifies on hover.
- A dashboard with calendar, weather, media, system and notes tabs.
- A launcher with app search and a `>` command mode.
- A notification center, OSD and clipboard history.
- An overview with a workspace switcher and live window thumbnails, plus timers and desktop widgets you can edit in place.
- A lock screen built as a Plasma 6 shell, with fingerprint and face unlock.
- Nexus, a settings app for appearance, panels, displays, network, updates and plugins.
- KWin integration: blur behind panels, global shortcuts, window rules and special workspaces.

## Screenshots

<table>
  <tr>
    <td><img src="assets/screenshots/desktop.webp" width="470" alt="The Caelestia desktop over a snowy cabin wallpaper, with clock, weather and performance widgets" /></td>
    <td><img src="assets/screenshots/desktop-mountain.webp" width="470" alt="The Caelestia desktop over a monochrome mountain-road wallpaper, with clock, weather and performance widgets" /></td>
  </tr>
  <tr>
    <td><img src="assets/screenshots/desktop-sunset.webp" width="470" alt="The dashboard weather tab open over a sunset wallpaper, showing current conditions, hourly and 7-day forecast" /></td>
    <td><img src="assets/screenshots/calendar.webp" width="470" alt="The calendar popout open over a minimal wallpaper, showing the month grid and upcoming events" /></td>
  </tr>
  <tr>
    <td><img src="assets/screenshots/shell-health.webp" width="470" alt="Nexus open to the Shell health page, with the health summary and start stat cards" /></td>
    <td><img src="assets/screenshots/lock-screen.webp" width="470" alt="The Caelestia lock screen over a frosted winter wallpaper, with weather, media, notifications and the password prompt" /></td>
  </tr>
</table>

## Install

Caelestia runs on Arch-based systems, Fedora 42 or later, and Debian-based distributions. You need systemd, KDE Plasma 6 on Wayland and Qt 6.9 or newer. X11 sessions are not supported.

```bash
curl -fsSL caelestiakde.com/install.sh | sh
```
The installer TUI walks through a preflight check (This Machine), a setup preset, a reviewable plan, administrator authorization, the run, and a result screen. Screens scale to the terminal size, keep decisions concise, and hide exhaustive details behind `D`; credits: ladybug-me and 0xSolanaceae. It keeps a per-run log, saves your answers for re-runs, and can resume an interrupted install. Run `caelestia-install --help` or press `?` in the TUI for keys and options; `--dry-run` prints the plan without changing anything, and `--demo` runs the full interactive flow with simulated steps and no changes.


## Update

Open Nexus with <kbd>Meta</kbd>+<kbd>U</kbd>, go to Updates, pick `main` or `dev`, and press Install Updates.

`main` is the stable branch. `dev` gets changes first and can break. Your shell settings live in `~/.config/caelestia/shell.json` and survive updates.

You can also update from the TUI installer or by running `update.sh` in your checkout.

## Uninstall

In Nexus, open System, then About, and press Uninstall Caelestia. The uninstaller opens in a terminal and asks you to confirm. It can restore the backups it made during install.

If the shell is not running, run `uninstall.sh` from your checkout, or choose Uninstall in the TUI installer.

## Troubleshooting

[docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) covers build failures, colors that don't apply, blur and screencast problems, lock screen issues and failed updates, with the command to run for each.

## FAQ

<details>
<summary>Do I need Hyprland?</summary>

No. This is the Plasma 6 build and it runs on KWin. Hyprland is only needed for the original [caelestia-dots/caelestia](https://github.com/caelestia-dots/caelestia) dotfiles.
</details>

<details>
<summary>Does it replace Plasma?</summary>

Plasma keeps running and KWin stays the compositor. Caelestia draws the bar, the desktop and the lock screen itself.
</details>

<details>
<summary>Will it change my KDE settings?</summary>

It writes the settings it needs, including shortcuts, window rules, autostart entries and the login theme, and keeps backups of the files it replaces. Uninstall can put them back. Your own dotfiles stay untouched.
</details>

<details>
<summary>Which branch should I use?</summary>

`main` for daily use, `dev` to test what lands next. The Updates page in Nexus lets you switch.
</details>

## Contributing

Pull requests go to the `dev` branch.

```bash
git clone https://github.com/caelestia-kde/caelestia ~/caelestia-kde
cd ~/caelestia-kde
bash scripts/setup.sh
```

[.github/CONTRIBUTING.md](.github/CONTRIBUTING.md) covers the edit, test and restart loop for QML, the C++ plugin, the lock screen and the installer, plus the code style. Design notes for the KWin plugin, blur, lock screen and shortcuts live in [docs/architecture](docs/architecture). CI runs the checks on every pull request, and the [Discord](https://discord.gg/qTkpHrHp5H) is the fastest place to ask a question.

## Credits

- [caelestia-dots/shell](https://github.com/caelestia-dots/shell) and [caelestia-dots/caelestia](https://github.com/caelestia-dots/caelestia) by [@soramanew](https://github.com/soramanew) for the design language and the shell this port is built on.
- [Bali10050](https://github.com/Bali10050/Darkly) for Darkly Qt.
- [wrymt](https://github.com/wrymt/darkly-gtk) for Darkly GTK.
- [Haidir](https://bitbucket.org/dirn-typo/yet-another-monochrome-icon-set) for the icon set.
- [liixini](https://github.com/liixini/skwd-wall) for skwd-wall.
- [luisbocanegra](https://github.com/luisbocanegra/plasma-audio-visualizer) for plasma-audio-visualizer.
- [dim-ghub](https://github.com/dim-ghub/caelestia-shell) for the v2.0.0 features.
- [dharmx](https://github.com/dharmx/walls) for the default wallpapers.
- [ItsXyzzy](https://github.com/ItsXyzzy) for desktop tabs and the battery popout ([mods.craigdowdall.dev](https://mods.craigdowdall.dev/)).

Thank you to all of our [contributors](https://github.com/caelestia-kde/caelestia/graphs/contributors) who have helped us make this project the best it can be!

## License

Caelestia is released under the GPL-3.0-or-later. See [LICENSE](LICENSE).

## Star history

<a href="https://www.star-history.com/?repos=caelestia-kde%2Fcaelestia&type=date&legend=top-left">
 <picture>
   <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/chart?repos=caelestia-kde/caelestia&type=date&theme=dark&legend=top-left&sealed_token=NFI4jXcoZAI26MlGX2jEasHMRd1PIS09clm_CVDS7SFGajH3wiHlN72P8WzuOQT2k2F71ZOCGl_xoy8eVpWlWtA0ACY3koK0NIS1-vLecN0vbvYgrZDN9kp8sQn7NT2xPNeilgrmzYWTzgdQYgskaDMGophAKmy6r6LUfQj8iFjy-Gunuqnte3EY14fX" />
   <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/chart?repos=caelestia-kde/caelestia&type=date&legend=top-left&sealed_token=NFI4jXcoZAI26MlGX2jEasHMRd1PIS09clm_CVDS7SFGajH3wiHlN72P8WzuOQT2k2F71ZOCGl_xoy8eVpWlWtA0ACY3koK0NIS1-vLecN0vbvYgrZDN9kp8sQn7NT2xPNeilgrmzYWTzgdQYgskaDMGophAKmy6r6LUfQj8iFjy-Gunuqnte3EY14fX" />
   <img alt="Star History Chart" src="https://api.star-history.com/chart?repos=caelestia-kde/caelestia&type=date&legend=top-left&sealed_token=NFI4jXcoZAI26MlGX2jEasHMRd1PIS09clm_CVDS7SFGajH3wiHlN72P8WzuOQT2k2F71ZOCGl_xoy8eVpWlWtA0ACY3koK0NIS1-vLecN0vbvYgrZDN9kp8sQn7NT2xPNeilgrmzYWTzgdQYgskaDMGophAKmy6r6LUfQj8iFjy-Gunuqnte3EY14fX" />
 </picture>
</a>
