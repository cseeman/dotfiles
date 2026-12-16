# Theming

One switcher changes the tmux theme, the Starship prompt palette, the Alacritty
and iTerm colors, and the light/dark mode that glow and Neovim follow.

```
~/.config/tmux/switch-theme.sh equinox      # switch both
~/.config/tmux/switch-theme.sh --list       # what is installed
~/.config/tmux/switch-theme.sh --current    # active theme + palette, warns on mismatch
~/.config/tmux/switch-theme.sh --menu       # picker (also bound to prefix + T)
```

## How it fits together

| File | Role |
|---|---|
| `themes.registry` | The theme list. Single source of truth. |
| `switch-theme.sh` | Reads the registry, switches tmux and Starship. |
| `bin/gen-starship-palettes.sh` | Generates Starship palettes from the tmux themes. |
| `config/theme-*.conf` | One tmux theme each. Colors only. |
| `config/theme.conf` | Symlink to the active theme. Not edited by hand. |
| `../starship.base.toml` | Prompt config; holds every palette. Generates the ignored `starship.toml`. |
| `~/.config/theme-mode` | `light` or `dark`. Written on every switch, read by Neovim at startup. |
| `../glow/glow.base.yml` | Generates the ignored `glow.yml`, with `style:` set to the mode. |
| `~/.config/alacritty/theme.toml` | Symlink into the alacritty-theme checkout, repointed on every switch. |
| `~/Library/Application Support/iTerm2/DynamicProfiles/00-theme.json` | iTerm profile named Theme, generated from the same alacritty-theme file. |

tmux switches by repointing `config/theme.conf` and sourcing the config.
Starship switches by rewriting its `palette =` line, which every shell picks up
on its next prompt, since Starship re-reads its config on each prompt render.

iTerm reloads dynamic profiles when the file changes, so every session whose
profile is Theme, or uses Theme as its parent, recolors at once. Make Theme the
default profile in iTerm (Settings > Profiles > Other Actions > Set as Default)
and give other dynamic profiles `"Dynamic Profile Parent Name": "Theme"`.

Neovim reads the mode file when it starts, so an open editor keeps its
background until restarted. glow picks the new style up on its next run.

## Adding a theme

1. Write `config/theme-<name>.conf`. Colors only: no `default-terminal`, no
   `command-alias`, no other global settings. Those live in `config/options.conf`
   so a theme switch cannot quietly change unrelated behavior.
2. Add a line to `themes.registry`: `name|file|mode|description|alacritty-theme`.
   The last column is a file name from `~/.config/alacritty/themes/themes/`,
   used for both Alacritty and iTerm; leave it empty to get carbonfox (dark) or
   dayfox (light).
3. Run `bin/gen-starship-palettes.sh` to generate the matching prompt palette.

The generator sources each theme into a throwaway tmux server and reads the
*resolved* colors back out, because the themes name their colors differently
(`mauve`, `iris`, `plum` all mean roughly the same thing). It maps tmux roles
onto prompt roles, so any theme works without a per-theme mapping table.

Palettes live between marker comments in `starship.base.toml` and are overwritten on
each run. To change a prompt color, change the tmux theme and regenerate; edits
inside the generated block do not survive.

## Light themes

Light themes also remap ANSI colors 7 and 8, which some tools (Claude Code among
them) use for muted status text. The terminal defaults are tuned for dark
backgrounds and fall to roughly 2.3:1 on a light one. Dark themes reset the pair
back to the terminal's own values.
