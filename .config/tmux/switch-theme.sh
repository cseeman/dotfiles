#!/usr/bin/env bash
#
# Unified theme switcher for tmux and Starship.
#
# Themes are declared once in themes.registry; this script and
# bin/gen-starship-palettes.sh both read it, so the tmux theme name and the
# Starship palette name are always the same string.
#
# tmux switches by repointing config/theme.conf at a theme file and sourcing
# the config. Starship switches by regenerating its config from the tracked
# starship.base.toml, which every shell picks up on its next prompt: Starship
# runs as a fresh process per prompt and re-reads the config each time.
#
# The theme's mode (light or dark) is also written to ~/.config/theme-mode for
# tools that only need to know that much: Neovim reads it for 'background', and
# glow's config is regenerated from glow.base.yml. Alacritty follows through a
# pointer file that imports one of the alacritty-theme files, and iTerm gets the
# same colors as a dynamic profile named Theme.

set -euo pipefail

PROGRAM=${0##*/}
readonly PROGRAM

TMUX_DIR=${TMUX_DIR:-$HOME/.config/tmux}
REPO_CONFIG=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
readonly TMUX_DIR REPO_CONFIG
readonly THEME_DIR="$TMUX_DIR/config"
readonly REGISTRY="$TMUX_DIR/themes.registry"
readonly ACTIVE_LINK="$THEME_DIR/theme.conf"
readonly STARSHIP_BASE="${STARSHIP_BASE:-$REPO_CONFIG/starship.base.toml}"
readonly STARSHIP_TOML="${STARSHIP_TOML:-$HOME/.config/starship.toml}"
readonly MODE_FILE="${THEME_MODE_FILE:-$HOME/.config/theme-mode}"
readonly GLOW_BASE="${GLOW_BASE:-$REPO_CONFIG/glow/glow.base.yml}"
readonly GLOW_YML="${GLOW_YML:-$HOME/Library/Preferences/glow/glow.yml}"
readonly ALACRITTY_THEMES="${ALACRITTY_THEMES:-$HOME/.config/alacritty/themes/themes}"
readonly ALACRITTY_POINTER="${ALACRITTY_POINTER:-$HOME/.config/alacritty/theme.toml}"
readonly ALACRITTY_DARK_DEFAULT="carbonfox"
readonly ALACRITTY_LIGHT_DEFAULT="dayfox"
readonly ITERM_PROFILES="${ITERM_PROFILES:-$HOME/Library/Application Support/iTerm2/DynamicProfiles}"
readonly CLAUDE_CONFIGS=("${CLAUDE_JSON:-$HOME/.claude.json}" "${CLAUDE_SETTINGS:-$HOME/.claude/settings.json}")

# Muted greys for ANSI 7 and 8. Tools such as Claude Code use these for status
# text; the terminal defaults are tuned for dark backgrounds and drop to ~2.3:1
# on a light theme, so light themes get a darker pair and dark themes get the
# terminal's own values back.
readonly LIGHT_ANSI7='66/5c/54'
readonly LIGHT_ANSI8='50/49/45'

# iTerm lifts any text color this close to the cell's background. Dark palettes
# such as Nord ship ANSI 0 and 8 at under 2:1, which Claude Code uses for dim text.
readonly ITERM_MIN_CONTRAST='0.3'

# Parallel arrays: bash 3.2 ships on macOS and has no associative arrays.
THEME_NAMES=()
THEME_FILES=()
THEME_MODES=()
THEME_DESCS=()
THEME_ALACRITTY=()

die() { printf '%s: %s\n' "$PROGRAM" "$*" >&2; exit 1; }
warn() { printf '%s: %s\n' "$PROGRAM" "$*" >&2; }

load_registry() {
    [[ -f $REGISTRY ]] || die "registry not found: $REGISTRY"
    local name file mode desc alacritty
    while IFS='|' read -r name file mode desc alacritty; do
        [[ -z $name || $name == \#* ]] && continue
        THEME_NAMES+=("$name")
        THEME_FILES+=("$file")
        THEME_MODES+=("$mode")
        THEME_DESCS+=("$desc")
        THEME_ALACRITTY+=("$alacritty")
    done < "$REGISTRY"
    [[ ${#THEME_NAMES[@]} -gt 0 ]] || die "registry is empty: $REGISTRY"
}

# Index of a theme name, or -1. Callers read the parallel arrays directly,
# which avoids the subshell that made the old get_theme_* helpers lose $mode.
theme_index() {
    local i
    for i in "${!THEME_NAMES[@]}"; do
        [[ ${THEME_NAMES[$i]} == "$1" ]] && { printf '%s' "$i"; return 0; }
    done
    printf '%s' -1
}

installed() { [[ -f "$THEME_DIR/${THEME_FILES[$1]}" ]]; }

current_theme() {
    [[ -L $ACTIVE_LINK ]] || return 1
    local target base i
    target=$(readlink "$ACTIVE_LINK")
    base=${target##*/}
    for i in "${!THEME_FILES[@]}"; do
        [[ ${THEME_FILES[$i]} == "$base" ]] && { printf '%s' "${THEME_NAMES[$i]}"; return 0; }
    done
    return 1
}

current_palette() {
    [[ -f $STARSHIP_TOML ]] || return 1
    sed -n "s/^palette *= *['\"]\\([^'\"]*\\)['\"].*/\\1/p" "$STARSHIP_TOML" | head -1
}

# Source the theme into a scratch server first. A theme with a syntax error
# would otherwise take the live config down with it.
validate_theme() {
    local file=$1 socket="theme-check-$$" output
    tmux -L "$socket" -f /dev/null new-session -d "sleep 5" >/dev/null 2>&1 \
        || { warn "could not start scratch tmux server; skipping validation"; return 0; }
    output=$(tmux -L "$socket" source-file "$file" 2>&1) || true
    tmux -L "$socket" kill-server >/dev/null 2>&1 || true
    [[ -z $output ]] || die "theme file has errors: $output"
}

apply_tmux() {
    local idx=$1 file="$THEME_DIR/${THEME_FILES[$1]}"
    validate_theme "$file"
    ln -sfn "$file" "$ACTIVE_LINK"

    if tmux has-session >/dev/null 2>&1; then
        tmux source-file "$TMUX_DIR/tmux.conf" >/dev/null 2>&1 \
            || warn "tmux reloaded with errors; run: tmux source-file $TMUX_DIR/tmux.conf"
        # Record the active theme so status lines, menus and other tools can
        # query it without resolving the symlink.
        tmux set-option -g @theme "${THEME_NAMES[$idx]}" 2>/dev/null || true
        tmux set-option -g @theme-mode "${THEME_MODES[$idx]}" 2>/dev/null || true
    fi
}

apply_starship() {
    local name=$1
    [[ -f $STARSHIP_BASE ]] || { warn "starship base config not found; skipping"; return 0; }
    if ! grep -q "^\[palettes\.$name\]" "$STARSHIP_BASE"; then
        warn "no starship palette '$name'; run bin/gen-starship-palettes.sh"
        return 0
    fi
    sed "s/^palette *=.*/palette = '$name'/" "$STARSHIP_BASE" > "$STARSHIP_TOML"
    grep -q "^palette = '$name'$" "$STARSHIP_TOML" || die "failed to set starship palette"
}

apply_mode() {
    mkdir -p "$(dirname "$MODE_FILE")"
    printf '%s\n' "$1" > "$MODE_FILE"
}

apply_glow() {
    [[ -f $GLOW_BASE ]] || return 0
    mkdir -p "$(dirname "$GLOW_YML")"
    sed "s/^style: .*/style: \"$1\"/" "$GLOW_BASE" > "$GLOW_YML"
}

# Path of the alacritty-theme file for a theme, falling back to the mode's default.
alacritty_file() {
    local idx=$1 mode=$2 name=${THEME_ALACRITTY[$1]}
    [[ -d $ALACRITTY_THEMES ]] || return 1
    if [[ -z $name ]]; then
        [[ $mode == light ]] && name=$ALACRITTY_LIGHT_DEFAULT || name=$ALACRITTY_DARK_DEFAULT
    fi
    [[ -f $ALACRITTY_THEMES/$name.toml ]] || { warn "no alacritty theme '$name' in $ALACRITTY_THEMES"; return 1; }
    printf '%s' "$ALACRITTY_THEMES/$name.toml"
}

apply_alacritty() {
    local file
    file=$(alacritty_file "$1" "$2") || return 0
    ln -sfn "$file" "$ALACRITTY_POINTER"
}

# Prints an iTerm dynamic profile holding an alacritty-theme file's colors.
# Keys the file lacks (cursor, selection) are left to the parent profile.
iterm_profile() {
    awk -v min_contrast="$ITERM_MIN_CONTRAST" '
    BEGIN {
        split("black red green yellow blue magenta cyan white", names, " ")
        for (i = 1; i <= 8; i++) {
            key["normal." names[i]] = "Ansi " (i - 1) " Color"
            key["bright." names[i]] = "Ansi " (i + 7) " Color"
        }
        key["primary.background"] = "Background Color"
        key["primary.foreground"] = "Foreground Color"
        key["cursor.cursor"] = "Cursor Color"
        key["cursor.text"] = "Cursor Text Color"
        key["selection.background"] = "Selection Color"
        key["selection.text"] = "Selected Text Color"
        n = split("Background Color,Foreground Color,Cursor Color,Cursor Text Color,Selection Color,Selected Text Color", order, ",")
        for (i = 0; i < 16; i++) order[++n] = "Ansi " i " Color"
    }
    function hex(s,   i, v) {
        v = 0; s = tolower(s)
        for (i = 1; i <= length(s); i++) v = v * 16 + index("0123456789abcdef", substr(s, i, 1)) - 1
        return v
    }
    /^\[/ { section = $0; gsub(/[][ ]/, "", section); sub(/^colors\./, "", section); next }
    match($0, /(#|0x)[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]/) {
        k = key[section "." $1]
        if (k != "") rgb[k] = substr($0, RSTART + RLENGTH - 6, 6)
    }
    END {
        print "{\"Profiles\": [{"
        print "  \"Name\": \"Theme\", \"Guid\": \"dotfiles-theme\", \"Tags\": [\"dotfiles\"],"
        print "  \"Dynamic Profile Parent Name\": \"Default\","
        printf "  \"Use Separate Colors for Light and Dark Mode\": false"
        printf ",\n  \"Minimum Contrast\": %s", min_contrast
        for (i = 1; i <= n; i++) {
            if (!(order[i] in rgb)) continue
            h = rgb[order[i]]
            printf ",\n  \"%s\": {\"Color Space\": \"sRGB\", \"Alpha Component\": 1, \"Red Component\": %.6f, \"Green Component\": %.6f, \"Blue Component\": %.6f}", \
                order[i], hex(substr(h, 1, 2)) / 255, hex(substr(h, 3, 2)) / 255, hex(substr(h, 5, 2)) / 255
        }
        print "\n}]}"
    }' "$1"
}

# iTerm reloads dynamic profiles on change, so sessions using Theme recolor at
# once. The 00- prefix loads it before the profiles that name it as parent.
apply_iterm() {
    local file out="$ITERM_PROFILES/00-theme.json" tmp
    [[ -d $ITERM_PROFILES ]] || return 0
    file=$(alacritty_file "$1" "$2") || return 0
    tmp=$(mktemp "$ITERM_PROFILES/../theme.json.XXXXXX")
    chmod 644 "$tmp"
    if ! iterm_profile "$file" > "$tmp"; then
        rm -f "$tmp"
        warn "could not build iTerm profile from $file"
        return 0
    fi
    if cmp -s "$tmp" "$out"; then rm -f "$tmp"; else mv "$tmp" "$out"; fi
}

# Running Claude sessions rewrite these files too, so skip no-op writes, replace
# by rename, and retry if one lands mid-update. Open sessions still need /theme.
apply_claude() {
    local theme="$1-ansi" file tmp before _
    command -v jq >/dev/null || { warn "jq not found; skipping claude theme"; return 0; }
    for file in "${CLAUDE_CONFIGS[@]}"; do
        [[ -s $file ]] || continue
        jq -e --arg t "$theme" '.theme == $t' "$file" >/dev/null 2>&1 && continue
        tmp=$(mktemp "$file.XXXXXX")
        for _ in 1 2 3; do
            before=$(cksum < "$file")
            jq --arg t "$theme" '.theme = $t' "$file" > "$tmp" || break
            if [[ $before == "$(cksum < "$file")" ]]; then
                mv "$tmp" "$file"
                break
            fi
        done
        if [[ -e $tmp ]]; then
            rm -f "$tmp"
            warn "could not update claude theme in $file"
        fi
    done
}

# tmux run-shell has no terminal on stdout and tmux keeps OSC 4 per pane, so
# inside tmux the greys go straight to each attached client's terminal.
ansi_ttys() {
    if [[ -n ${TMUX:-} ]]; then
        tmux list-clients -F '#{client_tty}'
    elif [[ -t 1 ]]; then
        tty
    fi
}

# shellcheck disable=SC1003  # the \\ is the OSC string terminator, not a quote
apply_ansi() {
    local seq target
    if [[ $1 == light ]]; then
        seq=$(printf '\033]4;7;rgb:%s\033\\\033]4;8;rgb:%s\033\\' "$LIGHT_ANSI7" "$LIGHT_ANSI8")
    else
        seq=$(printf '\033]104;7\033\\\033]104;8\033\\')
    fi
    while read -r target; do
        printf '%s' "$seq" > "$target" || warn "could not set greys on $target"
    done < <(ansi_ttys)
}

cmd_list() {
    local active i marker
    active=$(current_theme || true)
    printf 'Available themes:\n'
    for mode in dark light; do
        printf '\n  %s\n' "$mode"
        for i in "${!THEME_NAMES[@]}"; do
            [[ ${THEME_MODES[$i]} == "$mode" ]] || continue
            installed "$i" || continue
            marker='   '
            [[ ${THEME_NAMES[$i]} == "$active" ]] && marker=' * '
            printf '%s%-16s %s\n' "$marker" "${THEME_NAMES[$i]}" "${THEME_DESCS[$i]}"
        done
    done
    printf '\n'
}

cmd_current() {
    local theme palette
    theme=$(current_theme || printf '<unknown>')
    palette=$(current_palette || printf '<none>')
    printf 'tmux theme:       %s\n' "$theme"
    printf 'starship palette: %s\n' "$palette"
    printf 'mode:             %s\n' "$(cat "$MODE_FILE" 2>/dev/null || printf '<unset>')"
    if [[ $theme != "$palette" ]]; then
        printf '\nMismatch: run "%s %s" to bring them back in sync.\n' "$PROGRAM" "$theme"
        return 1
    fi
}

# Build the menu from the registry so it can never drift from --list.
cmd_menu() {
    [[ -n ${TMUX:-} ]] || die "--menu requires a tmux session"
    local args=() i key n=0
    local keys='123456789abcdefghijklmnopqrstuvwxyz'
    local last_mode=''
    for i in "${!THEME_NAMES[@]}"; do
        installed "$i" || continue
        if [[ ${THEME_MODES[$i]} != "$last_mode" ]]; then
            # A separator also ends tmux's flag parsing, which would otherwise
            # read the leading "-" of a non-selectable header as an option.
            args+=("")
            args+=("-#[nodim,align=centre]${THEME_MODES[$i]}" '' '')
            last_mode=${THEME_MODES[$i]}
        fi
        key=${keys:$n:1}
        args+=("${THEME_NAMES[$i]}" "$key" "run-shell '$TMUX_DIR/switch-theme.sh ${THEME_NAMES[$i]}'")
        n=$((n + 1))
    done
    tmux display-menu -T ' theme ' -x C -y C "${args[@]}"
}

cmd_switch() {
    local name=$1 idx
    idx=$(theme_index "$name")
    [[ $idx -ge 0 ]] || { printf '%s: unknown theme %s\n\n' "$PROGRAM" "$name" >&2; cmd_list >&2; exit 1; }
    installed "$idx" || die "theme file missing: $THEME_DIR/${THEME_FILES[$idx]}"

    apply_tmux "$idx"
    [[ $SKIP_STARSHIP == 1 ]] || apply_starship "$name"
    apply_mode "${THEME_MODES[$idx]}"
    apply_glow "${THEME_MODES[$idx]}"
    apply_alacritty "$idx" "${THEME_MODES[$idx]}"
    apply_iterm "$idx" "${THEME_MODES[$idx]}"
    apply_claude "${THEME_MODES[$idx]}"
    apply_ansi "${THEME_MODES[$idx]}"

    printf 'Switched to %s (%s)\n' "$name" "${THEME_MODES[$idx]}"
    [[ $SKIP_STARSHIP == 1 ]] || printf 'Starship palette applies at the next prompt.\n'
    if [[ -n ${TMUX:-} ]]; then
        tmux display-message "theme: $name" || true
    fi
}

usage() {
    cat <<USAGE
$PROGRAM - switch the tmux theme, Starship palette, Alacritty, iTerm and Claude Code themes, and light/dark mode together

Usage:
  $PROGRAM <theme>        switch to a theme
  $PROGRAM --list         list installed themes by mode
  $PROGRAM --current      show the active theme and palette
  $PROGRAM --menu         open an interactive picker (inside tmux)
  $PROGRAM --help         show this message

Options:
  --no-starship           leave the Starship palette alone

Themes are declared in themes.registry. After adding one, run
bin/gen-starship-palettes.sh to generate its Starship palette.
USAGE
}

main() {
    load_registry
    SKIP_STARSHIP=0
    local positional=()

    while [[ $# -gt 0 ]]; do
        case $1 in
            -h|--help)    usage; return 0 ;;
            -l|--list)    cmd_list; return 0 ;;
            -c|--current) cmd_current; return $? ;;
            -m|--menu)    cmd_menu; return 0 ;;
            --no-starship) SKIP_STARSHIP=1 ;;
            --)           shift; positional+=("$@"); break ;;
            -*)           die "unknown option: $1 (try --help)" ;;
            *)            positional+=("$1") ;;
        esac
        shift
    done

    case ${#positional[@]} in
        0) cmd_list; printf 'Usage: %s <theme>   (--help for more)\n' "$PROGRAM" ;;
        1) cmd_switch "${positional[0]}" ;;
        *) die "expected one theme name, got ${#positional[@]}" ;;
    esac
}

main "$@"
