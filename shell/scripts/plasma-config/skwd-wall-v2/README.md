## skwd-wall-v2

Thx to [liixini](https://github.com/liixini) for the beautiful wallpaper switcher.

The configuration file is stored at `$HOME/.config/skwd-wall-v2/config.json`

A default config file is provided by us in order to make skwd-wall work flawlessly with our shell.

Following options are the most important changes done in our config.json

- Drawing transitions are enabled by default for the wallpapers in the bundled `caelestia-digital` pack. The `drawing` block turns on automatic preparation while keeping the global default off; the export helper adds a `drawing.wallpapers` entry for each file in the pack once the model pack (`skwd-drawing-model`) is installed. Unprepared wallpapers keep using the ordinary transition.
    ```json
    "drawing": {
      "autoPrepare": true,
      "durationMs": 1200,
      "enabled": false
    }
    ```
    The export helper installs `skwd-paper-v2-compat.sh` under `${XDG_CONFIG_HOME:-$HOME/.config}/caelestia/`, points `paths.paperBin` at it, and builds a small Vulkan layer under `caelestia/skwd-gpu-stream/` when a C compiler is available. `skwd-paper-plasma` 1.0.0-beta.29 imports its OPAQUE_FD transition stream through `GL_EXT_memory_object_fd`; on Intel Gen20+ GPUs (Arc B-series and newer, `xe` driver) Mesa's Vulkan and OpenGL drivers choose different tilings for that image, which renders a block mosaic during Drawing transitions. The wrapper loads the layer for static wallpapers on those GPUs so the GPU stream stays at full resolution. Otherwise static wallpapers fall back to the CPU frame stream, stripping the plugin's empty GPU UUID variables; when one presenter feeds several outputs, fallback transitions are streamed at a 1280 px long edge (`SKWD_COMPAT_STREAM_MAX_EDGE` overrides it) so multi-monitor CPU frame uploads stay smooth at 30 fps, while single-output transitions and the settled still are presented at full resolution. Video wallpapers still use the GPU stream.
- `transition.fps` is capped at 30 so CPU-rendered Drawing preludes stay light enough to finish on time:
    ```json
    "transition": {
      "fps": 30
    }
    ```

- Post processing command is set to use `caelestia-color` to apply wallpapers. As a result, `caelestia-color` generates colors for the shell and also applies wallpaper to quickshell wallpaper layer, plasma wallpaper plugin and lockscreen. Hence, skwd-wall does not own color generation for the shell. Color options under Nexus -> Appearance -> Colors are still valid.
    ```json
    "postProcessing": [
        {
            "command": "SKWD_WALLD=1 PATH=$HOME/.local/bin:$PATH caelestia-color wallpaper -f %thumb% -a %path%",
            "type": "all"
        }
    ]
    ```

- The "Who drives color" option in skwd-wall is set to skwd-wall itself. Although, it provides caelestia as an option, but due to runtime injection of the bin files for caelestia, skwd-wall fails to recognize caelestia-color in path from time to time. Hence, direct path is preferred (used in postProcessing)
    ```json
    "theme": {
        "authority": "skwd",
        "policy": "wallpaper"
    }
    ```
- The WlrLayer for skwd-paper-plugin is set to `background` to avoid conflict with shell desktop, which resides on `WlrLayer.Bottom`.
    ```json
    "paper": {
        "wallpaperLayer": "background"
    }
    ```