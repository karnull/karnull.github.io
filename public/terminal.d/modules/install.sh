#!/bin/sh
# terminal.d/modules/install.sh -- everything that puts files on this machine.
#
# Three catalogs, all data-driven:
#   tools    packages, via whatever package manager the host has
#   configs  dotfiles, backed up before they are overwritten
#   scripts  standalone scripts into ~/.local/bin

INSTALL_BIN="${TERMINAL_BIN_DIR:-$HOME/.local/bin}"

install_main() {
    while :; do
        ui_banner
        ui_head "install"
        ui_kv "host" "$(sys_os) / $(sys_pm)"
        ui_kv "bin dir" "$INSTALL_BIN"
        sys_dry && ui_warn "TERMINAL_DRY_RUN=1 -- nothing will be written"
        printf '\n'

        ui_menu "enter select . q back" \
            "tools|tools|packages the dotfiles expect" \
            "configs|configs|per-tool configuration files" \
            "scripts|scripts|standalone scripts into ~/.local/bin" \
            "back|back|return to the main menu" || return 0

        case "$MENU_CHOICE" in
            tools)   install_tools_menu ;;
            configs) install_configs_menu ;;
            scripts) install_scripts_menu ;;
            *)       return 0 ;;
        esac
    done
}

#- tools --------------------------------------------------------------------

install_tools_menu() {
    _f=$(net_data tools) || { ui_err "catalog unavailable"; ui_pause; return 1; }

    while :; do
        ui_banner
        ui_head "install / tools"
        _pm=$(sys_pm)
        if [ "$_pm" = none ]; then
            ui_warn "no supported package manager found -- showing status only"
        else
            ui_kv "manager" "$_pm"
        fi
        printf '\n'

        set --
        _missing=0
        while IFS='|' read -r _n _bin _brew _apt _pac _desc; do
            case "$_n" in '' | \#*) continue ;; esac
            sys_trim "$_n";    _n=$TRIMMED
            sys_trim "$_bin";  _bin=$TRIMMED
            sys_trim "$_desc"; _desc=$TRIMMED
            if sys_has "$_bin"; then
                _st="${C_GREEN}[ok]${C_RESET}"
            else
                _st="${C_RED}[--]${C_RESET}"
                _missing=$((_missing + 1))
            fi
            set -- "$@" "$_n|$_n|$_st $_desc"
        done < "$_f"

        set -- "$@" "__all|install all|$_missing missing on this host"
        set -- "$@" "__back|back|"

        ui_menu "enter install . q back" "$@" || return 0
        case "$MENU_CHOICE" in
            __back) return 0 ;;
            __all)  install_tools_all "$_f" ;;
            *)      install_tool_one "$_f" "$MENU_CHOICE" ;;
        esac
    done
}

# install_pkg_for <line> -- package name for this host's manager
install_pkg_for() {
    _line=$1
    _pm=$(sys_pm)
    IFS='|' read -r _n _bin _brew _apt _pac _d <<PKG
$_line
PKG
    sys_trim "$_n";    _n=$TRIMMED
    sys_trim "$_brew"; _brew=$TRIMMED
    sys_trim "$_apt";  _apt=$TRIMMED
    sys_trim "$_pac";  _pac=$TRIMMED
    case "$_pm" in
        brew)   printf '%s\n' "${_brew:-$_n}" ;;
        apt)    printf '%s\n' "${_apt:-$_n}" ;;
        pacman) printf '%s\n' "${_pac:-$_n}" ;;
        *)      printf '%s\n' "$_n" ;;
    esac
}

install_tool_one() {
    _line=$(sys_row "$1" "$2")
    [ -z "$_line" ] && return 1
    _bin=$(sys_field "$_line" 2)

    ui_head "install / tools / $2"
    if sys_has "$_bin"; then
        ui_ok "$2 is already installed ($(command -v "$_bin"))"
        ui_pause
        return 0
    fi

    _pkg=$(install_pkg_for "$_line")
    _cmd=$(sys_install_cmd "$_pkg") || {
        ui_err "no package manager available for $2"
        ui_note "package name would be: $_pkg"
        ui_pause
        return 1
    }

    ui_kv "package" "$_pkg"
    ui_kv "command" "$_cmd"
    _rc=1
    if ui_confirm "run it?"; then
        sys_exec "$_cmd" && _rc=0
    else
        ui_note "skipped"
    fi
    ui_pause
    return $_rc
}

install_tools_all() {
    ui_head "install / tools / all missing"
    _list=''
    while IFS= read -r _line; do
        case "$_line" in '' | \#*) continue ;; esac
        _bin=$(sys_field "$_line" 2)
        sys_has "$_bin" && continue
        _list="$_list $(install_pkg_for "$_line")"
    done < "$1"

    sys_trim "$_list"
    _list=$TRIMMED
    if [ -z "$_list" ]; then
        ui_ok "nothing missing"
        ui_pause
        return 0
    fi

    _cmd=$(sys_install_cmd "$_list") || {
        ui_err "no package manager available"
        ui_pause
        return 1
    }
    ui_kv "packages" "$_list"
    printf '\n'
    ui_note "$_cmd"
    if ui_confirm "install all of these?"; then
        sys_exec "$_cmd"
    else
        ui_note "skipped"
    fi
    ui_pause
}

#- configs ------------------------------------------------------------------

install_configs_menu() {
    _f=$(net_data configs) || { ui_err "catalog unavailable"; ui_pause; return 1; }

    while :; do
        ui_banner
        ui_head "install / configs"
        ui_note "existing files are backed up before anything is written"
        printf '\n'

        set --
        _seen=' '
        while IFS='|' read -r _n _url _dest _desc _req _then; do
            case "$_n" in '' | \#*) continue ;; esac
            sys_trim "$_n";    _n=$TRIMMED
            case "$_seen" in *" $_n "*) continue ;; esac
            _seen="$_seen$_n "
            sys_trim "$_dest"; _dest=$TRIMMED
            sys_trim "$_desc"; _desc=$TRIMMED
            _dest=$(sys_expand_home "$_dest")
            if [ -e "$_dest" ]; then
                _st="${C_YELLOW}[present]${C_RESET}"
            else
                _st="${C_DIM}[absent]${C_RESET}"
            fi
            set -- "$@" "$_n|$_n|$_st $_desc"
        done < "$_f"

        set -- "$@" "__all|install all|write every available config"
        set -- "$@" "__back|back|"

        ui_menu "enter install . q back" "$@" || return 0
        case "$MENU_CHOICE" in
            __back) return 0 ;;
            __all)  install_configs_all "$_f" ;;
            *)      install_config_one "$_f" "$MENU_CHOICE" ;;
        esac
    done
}

# A config spanning several files has one row per file, all under its name.
install_config_one() {
    _rows=$(sys_rows "$1" "$2")
    [ -z "$_rows" ] && return 1

    ui_head "install / configs / $2"
    while IFS= read -r _line; do
        ui_kv "source" "$(sys_field "$_line" 2)"
        ui_kv "target" "$(sys_expand_home "$(sys_field "$_line" 3)")"
    done <<ROWS
$_rows
ROWS
    _req=$(sys_field "$(printf '%s\n' "$_rows" | head -n 1)" 5)
    [ -n "$_req" ] && ui_kv "requires" "$_req or later"
    _then=$(sys_field "$(printf '%s\n' "$_rows" | head -n 1)" 6)
    case "$_then" in
        '') ;;
        git-include\ *) ui_kv "then" "include ${_then#git-include } at the top of your git config, so your own settings win" ;;
        *) ui_kv "then" "$_then" ;;
    esac

    install_config_ready "$_rows" || { ui_pause; return 1; }

    _rc=1
    if ui_confirm "install $2 config?"; then
        install_config_write "$_rows" && install_config_then "$_rows" && _rc=0
    else
        ui_note "skipped"
    fi
    ui_pause
    return $_rc
}

# install_config_ready <rows> -- every source exists and the first row's requirement is met
install_config_ready() {
    _ready=0
    _present=0
    while IFS= read -r _line; do
        _url=$(sys_field "$_line" 2)
        [ -e "$(sys_expand_home "$(sys_field "$_line" 3)")" ] && _present=1
        net_exists "$_url" || { ui_err "source unavailable: $_url"; _ready=1; }
    done <<ROWS
$1
ROWS
    sys_requires "$(sys_field "$(printf '%s\n' "$1" | head -n 1)" 5)" || _ready=1
    [ "$_ready" = 0 ] && [ "$_present" = 1 ] && ui_warn "existing files will be backed up first"
    return $_ready
}

# install_config_write <rows> -- download and back up everything before replacing anything
install_config_write() {
    if sys_dry; then
        while IFS= read -r _line; do
            ui_note "dry-run: $(sys_field "$_line" 2) -> $(sys_expand_home "$(sys_field "$_line" 3)")"
        done <<ROWS
$1
ROWS
        return 0
    fi

    _stage="$TUI_CACHE/config"
    rm -rf "$_stage"
    mkdir -p "$_stage" || return 1

    _i=0
    while IFS= read -r _line; do
        _i=$((_i + 1))
        _url=$(sys_field "$_line" 2)
        net_download "$_url" "$_stage/$_i" || { ui_err "download failed: $_url"; return 1; }
    done <<ROWS
$1
ROWS

    _stamp=$(date +%Y%m%d%H%M%S)
    while IFS= read -r _line; do
        _dest=$(sys_expand_home "$(sys_field "$_line" 3)")
        _dir=$(dirname "$_dest")
        mkdir -p "$_dir" 2>/dev/null || { ui_err "cannot create $_dir -- no file was replaced"; return 1; }
        [ -e "$_dest" ] || continue
        cp -R "$_dest" "$_dest.bak.$_stamp" 2>/dev/null || {
            ui_err "cannot back up $_dest -- no file was replaced"
            return 1
        }
        ui_note "backed up -> $_dest.bak.$_stamp"
    done <<ROWS
$1
ROWS

    _i=0
    while IFS= read -r _line; do
        _i=$((_i + 1))
        _dest=$(sys_expand_home "$(sys_field "$_line" 3)")
        mv "$_stage/$_i" "$_dest" 2>/dev/null || {
            ui_err "cannot write $_dest -- files before it were replaced, originals are in the .bak copies"
            return 1
        }
        ui_ok "$_dest"
    done <<ROWS
$1
ROWS
}

# install_config_then <rows> -- run the first row's follow-up step, if it names one
install_config_then() {
    _then=$(sys_field "$(printf '%s\n' "$1" | head -n 1)" 6)
    case "$_then" in
        '') return 0 ;;
        git-include\ *) install_git_include "${_then#git-include }" ;;
        *)
            ui_err "unknown follow-up step: $_then"
            return 1
            ;;
    esac
}

# install_git_included <config> <path> -- true if <config> already includes <path>
install_git_included() {
    [ -f "$1" ] || return 1
    if sys_has git; then
        git config --file "$1" --get-all include.path 2>/dev/null | grep -qxF "$2"
    else
        # Without git, look for the exact line install_git_include writes.
        grep -qF "path = $2" "$1"
    fi
}

# install_git_include <path> -- include <path> first in the visitor's global git config
# Not git config --add: that appends, and an include applies where it sits, so ours would override theirs.
install_git_include() {
    _inc=$1
    # git reads the XDG file before ~/.gitconfig, so the top of whichever comes first is the earliest point.
    _gc="${XDG_CONFIG_HOME:-$HOME/.config}/git/config"
    [ -f "$_gc" ] || _gc="$HOME/.gitconfig"

    if install_git_included "$_gc" "$_inc"; then
        ui_ok "already included from $_gc"
        return 0
    fi
    if sys_dry; then
        ui_note "dry-run: include $_inc at the top of $_gc"
        return 0
    fi

    _tmp="$_gc.tui.$$"
    {
        printf '[include]\n\tpath = %s\n\n' "$_inc"
        if [ -f "$_gc" ]; then cat "$_gc"; fi
    } > "$_tmp" || {
        rm -f "$_tmp"
        ui_err "cannot write next to $_gc"
        return 1
    }
    if [ -f "$_gc" ]; then
        _bak="$_gc.bak.$(date +%Y%m%d%H%M%S)"
        cp "$_gc" "$_bak" 2>/dev/null || {
            rm -f "$_tmp"
            ui_err "cannot back up $_gc -- leaving it untouched"
            return 1
        }
        ui_note "backed up -> $_bak"
    fi
    # Written through rather than moved, so a symlinked config keeps its link and its permissions.
    if ! cat "$_tmp" > "$_gc"; then
        rm -f "$_tmp"
        ui_err "cannot write $_gc"
        return 1
    fi
    rm -f "$_tmp"
    ui_ok "included $_inc from $_gc"
}

install_configs_all() {
    ui_head "install / configs / all"
    ui_confirm "write every available config?" || { ui_note "skipped"; ui_pause; return 0; }
    printf '\n'
    for _n in $(sys_names "$1"); do
        ui_info "$_n"
        _rows=$(sys_rows "$1" "$_n")
        if install_config_ready "$_rows"; then
            { install_config_write "$_rows" && install_config_then "$_rows"; } ||
                ui_note "  ($_n not installed)"
        else
            ui_note "  ($_n skipped)"
        fi
    done
    ui_pause
}

#- scripts ------------------------------------------------------------------

install_scripts_menu() {
    _f=$(net_data scripts) || { ui_err "catalog unavailable"; ui_pause; return 1; }

    while :; do
        ui_banner
        ui_head "install / scripts"
        ui_kv "target" "$INSTALL_BIN"
        case ":$PATH:" in
            *":$INSTALL_BIN:"*) : ;;
            *) ui_warn "$INSTALL_BIN is not on \$PATH" ;;
        esac
        printf '\n'

        set --
        while IFS='|' read -r _n _url _as _desc; do
            case "$_n" in '' | \#*) continue ;; esac
            sys_trim "$_n";    _n=$TRIMMED
            sys_trim "$_as";   _as=$TRIMMED
            sys_trim "$_desc"; _desc=$TRIMMED
            if [ -x "$INSTALL_BIN/$_as" ]; then
                _st="${C_GREEN}[ok]${C_RESET}"
            else
                _st="${C_RED}[--]${C_RESET}"
            fi
            set -- "$@" "$_n|$_n|$_st $_desc"
        done < "$_f"

        set -- "$@" "__all|install all|fetch every script"
        set -- "$@" "__back|back|"

        ui_menu "enter install . q back" "$@" || return 0
        case "$MENU_CHOICE" in
            __back) return 0 ;;
            __all)  install_scripts_all "$_f" ;;
            *)      install_script_one "$_f" "$MENU_CHOICE" ;;
        esac
    done
}

install_script_one() {
    _line=$(sys_row "$1" "$2")
    [ -z "$_line" ] && return 1
    _url=$(sys_field "$_line" 2)
    _as=$(sys_field "$_line" 3)
    _dest="$INSTALL_BIN/$_as"

    ui_head "install / scripts / $2"
    ui_kv "source" "$_url"
    ui_kv "target" "$_dest"

    _rc=1
    if ui_confirm "install $2?"; then
        mkdir -p "$INSTALL_BIN" 2>/dev/null
        if sys_place "$_url" "$_dest"; then
            _rc=0
            sys_dry || chmod +x "$_dest" 2>/dev/null || _rc=1
        fi
    else
        ui_note "skipped"
    fi
    ui_pause
    return $_rc
}

install_scripts_all() {
    ui_head "install / scripts / all"
    ui_confirm "fetch every script into $INSTALL_BIN?" || { ui_note "skipped"; ui_pause; return 0; }
    printf '\n'
    mkdir -p "$INSTALL_BIN" 2>/dev/null
    while IFS= read -r _line; do
        case "$_line" in '' | \#*) continue ;; esac
        _url=$(sys_field "$_line" 2)
        _as=$(sys_field "$_line" 3)
        if sys_place "$_url" "$INSTALL_BIN/$_as"; then
            sys_dry || chmod +x "$INSTALL_BIN/$_as" 2>/dev/null
        fi
    done < "$1"
    ui_pause
}

#- non-interactive entrypoint (used by the shell mode) -----------------------
# install_cmd <tools|configs|scripts> [name ...]

install_cmd() {
    _kind=${1:-}
    shift 2>/dev/null || :
    case "$_kind" in
        tool | tools)     _f=$(net_data tools); _dfield=6 ;;
        config | configs) _f=$(net_data configs); _dfield=4 ;;
        script | scripts) _f=$(net_data scripts); _dfield=4 ;;
        *)
            ui_err "usage: install <tools|configs|scripts> [name ...]"
            return 2
            ;;
    esac
    [ -n "$_f" ] || { ui_err "catalog unavailable"; return 1; }

    if [ $# -eq 0 ]; then
        install_list "$_f" "$_kind" "$_dfield"
        return 0
    fi

    _status=0
    for _name in "$@"; do
        if [ -z "$(sys_row "$_f" "$_name")" ]; then
            ui_err "unknown entry: $_name"
            _status=1
            continue
        fi
        case "$_kind" in
            tool | tools)     install_tool_one "$_f" "$_name" ;;
            config | configs) install_config_one "$_f" "$_name" ;;
            script | scripts) install_script_one "$_f" "$_name" ;;
        esac || _status=1
    done
    return $_status
}

install_list() {
    # install_list <file> <title> <description-field>
    ui_head "$2"
    _seen=' '
    while IFS= read -r _line; do
        case "$_line" in '' | \#*) continue ;; esac
        _n=$(sys_field "$_line" 1)
        case "$_seen" in *" $_n "*) continue ;; esac
        _seen="$_seen$_n "
        _d=$(sys_field "$_line" "$3")
        ui_kv "$_n" "$_d"
    done < "$1"
}
