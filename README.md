<h1 align="center">
  <img src="assets/logo.svg" alt="Caelestia logo" width="96">
  <br>
  Caelestia
</h1>

<p align="center">
  A fluid, morphing interface for your Linux desktop.
  <br>
  A community port of the <a href="https://github.com/caelestia-dots/shell">Caelestia Quickshell desktop</a> to KDE Plasma 6.
</p>

<p align="center">
  <a href="#install">Install</a> ·
  <a href="#screenshots">Screenshots</a> ·
  <a href="docs/TROUBLESHOOTING.md">Troubleshooting</a> ·
  <a href=".github/CONTRIBUTING.md">Contributing</a> ·
  <a href="https://discord.gg/qTkpHrHp5H">Discord</a>
</p>

<p align="center">
  <a href="https://github.com/caelestia-kde/caelestia/releases/latest"><img src="https://img.shields.io/github/v/release/caelestia-kde/caelestia?label=release&style=flat-square" alt="Latest release"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0--or--later-blue?style=flat-square" alt="License: GPL-3.0-or-later"></a>
  <a href="https://github.com/caelestia-kde/caelestia/actions/workflows/validate.yml"><img src="https://github.com/caelestia-kde/caelestia/actions/workflows/validate.yml/badge.svg" alt="Validate workflow status"></a>
  <a href="https://caelestiakde.com"><img src="https://img.shields.io/badge/website-caelestiakde.com-9bd0cc?style=flat-square" alt="Website"></a>
</p>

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

**Requirements**

Caelestia runs on Arch-based systems, Fedora 42 or later, and Debian-based distributions. You need systemd, KDE Plasma 6 on Wayland and Qt 6.9 or newer. X11 sessions are not supported.

```bash
curl -fsSL caelestiakde.com/install.sh | sh
```

The installer detects your distribution, installs the packages and copies the shell into place, keeping a backup of any config file it replaces. If you would rather read it first, the script is [install.sh](https://github.com/caelestia-kde/caelestia/blob/main/install.sh) and the step-by-step guide is on [caelestiakde.com/install](https://caelestiakde.com/install).


## Good to know

- **Does it replace Plasma?** No. Caelestia replaces the shell surfaces; KWin remains the compositor and Plasma apps and services are untouched.
- **Which branch should I run?** `main` is the stable branch. `dev` gets changes first and can break. Use whatever suits your personal danger level!
- **Something broke?** Check [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md), ask on [Discord](https://discord.gg/qTkpHrHp5H) or open an issue.

## Contributing

Bug fixes, features, translations and plugins are all welcome. Read [.github/CONTRIBUTING.md](.github/CONTRIBUTING.md) first.

```bash
git clone https://github.com/caelestia-kde/caelestia ~/caelestia-kde
cd ~/caelestia-kde
bash scripts/setup.sh  # full install, do this at least once
make test              # tests CI runs
make check             # linters CI runs
```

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

## Community

Caelestia is a community port of [caelestia-dots/shell](https://github.com/caelestia-dots/shell), by soramanew and the Caelestia contributors.

Thank you to all of our contributors who have helped us make this project the best it can be!

<p align="center">
  <a href="https://github.com/caelestia-kde/caelestia/graphs/contributors">
    <img src="https://contrib.rocks/image?repo=caelestia-kde/caelestia" alt="Caelestia contributors">
  </a>
</p>

## Star history

<a href="https://www.star-history.com/?repos=caelestia-kde%2Fcaelestia&type=date&legend=top-left">
 <picture>
   <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/chart?repos=caelestia-kde/caelestia&type=date&theme=dark&legend=top-left&sealed_token=NFI4jXcoZAI26MlGX2jEasHMRd1PIS09clm_CVDS7SFGajH3wiHlN72P8WzuOQT2k2F71ZOCGl_xoy8eVpWlWtA0ACY3koK0NIS1-vLecN0vbvYgrZDN9kp8sQn7NT2xPNeilgrmzYWTzgdQYgskaDMGophAKmy6r6LUfQj8iFjy-Gunuqnte3EY14fX" />
   <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/chart?repos=caelestia-kde/caelestia&type=date&legend=top-left&sealed_token=NFI4jXcoZAI26MlGX2jEasHMRd1PIS09clm_CVDS7SFGajH3wiHlN72P8WzuOQT2k2F71ZOCGl_xoy8eVpWlWtA0ACY3koK0NIS1-vLecN0vbvYgrZDN9kp8sQn7NT2xPNeilgrmzYWTzgdQYgskaDMGophAKmy6r6LUfQj8iFjy-Gunuqnte3EY14fX" />
   <img alt="Star History Chart" src="https://api.star-history.com/chart?repos=caelestia-kde/caelestia&type=date&legend=top-left&sealed_token=NFI4jXcoZAI26MlGX2jEasHMRd1PIS09clm_CVDS7SFGajH3wiHlN72P8WzuOQT2k2F71ZOCGl_xoy8eVpWlWtA0ACY3koK0NIS1-vLecN0vbvYgrZDN9kp8sQn7NT2xPNeilgrmzYWTzgdQYgskaDMGophAKmy6r6LUfQj8iFjy-Gunuqnte3EY14fX" />
 </picture>
</a>

## License

Caelestia is released under the GPL-3.0-or-later. See [LICENSE](LICENSE).