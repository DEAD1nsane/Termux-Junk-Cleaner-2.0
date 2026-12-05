#!/data/data/com.termux/files/usr/bin/env bash
#
##   Termux-Junk-Cleaner-2.0  :       Junk cleaner
##   Maintainer               :       DEAD1nsane
##   Original author          :       ArjunCodesmith
##   Version                  :       3.0.0
##   Github                   :       https://github.com/DEAD1nsane/Termux-Junk-Cleaner-2.0
#
##    Termux-Junk-Cleaner-2.0  Copyright (C) 2024-2026  ArjunCodesmith (original),
##    DEAD1nsane (maintainer, v3.0 interactive UI, 34 cleanup categories and safety model)

set -u
umask 077

author="DEAD1nsane"
original_author="ArjunCodesmith"
version="v3.0.0"

HOME_DIR="${HOME:-/data/data/com.termux/files/home}"
PREFIX_DIR="${PREFIX:-/data/data/com.termux/files/usr}"
TMP_DIR="${TMPDIR:-/data/data/com.termux/files/usr/tmp}"
CACHE_DIR="$HOME_DIR/.cache"
APP_CACHE_DIR="/data/data/com.termux/cache"

LOG_FILE="$HOME_DIR/.cleanup_log.txt"
JSONL_FILE="$HOME_DIR/.cleanup_history.jsonl"
LOG_BUFFER=""

declare -i files_deleted=0
declare -i packages_cleaned=0
declare -i packages_removed=0
declare -i bytes_freed=0
declare -i dirs_deleted=0
declare -i links_deleted=0
start_time=$(date +%s)

FORCE_ENABLED=0
DRY_RUN=0
RUN_ALL=0
ASSUME_YES=0
SHOW_INFO=0
SHOW_HISTORY=0
SHOW_LIST=0
JSON_OUT=0
MAX_AGE_DAYS=0
TARGET_KEYS=()
EXCLUDE_KEYS=()

RED=''
GREEN=''
DARK_GREEN=''
WHITE=''
GREY=''
RESET=''

setup_colors() {
    if [ "${NO_COLOR:-0}" = "1" ] || [ ! -t 1 ]; then
        return 0
    fi
    RED='\e[1;31m'
    GREEN='\e[1;32m'
    DARK_GREEN='\e[38;2;37;190;106m'
    WHITE='\e[1;37m'
    GREY='\e[0;37m'
    RESET='\e[0m'
}

dir_bytes() {
    if [ -d "$1" ]; then
        du -sb "$1" 2>/dev/null | cut -f1
    else
        echo 0
    fi
}

human() {
    local b="${1:-0}"
    if command -v numfmt &>/dev/null; then
        numfmt --to=iec --suffix=B "$b" 2>/dev/null || echo "${b}B"
        return 0
    fi
    if [ "$b" -ge 1073741824 ]; then
        awk "BEGIN {printf \"%.1fGB\", $b/1073741824}"
    elif [ "$b" -ge 1048576 ]; then
        awk "BEGIN {printf \"%.1fMB\", $b/1048576}"
    elif [ "$b" -ge 1024 ]; then
        awk "BEGIN {printf \"%.1fKB\", $b/1024}"
    else
        echo "${b}B"
    fi
}

log_msg() {
    LOG_BUFFER+="[$(date '+%Y-%m-%d %H:%M:%S')] $1"$'\n'
}

json_summary() {
    local elapsed
    elapsed=$(($(date +%s) - start_time))
    printf '{"version":"%s","files_deleted":%d,"dirs_deleted":%d,"links_deleted":%d,"packages_cleaned":%d,"packages_removed":%d,"bytes_freed":%d,"size_freed":"%s","elapsed_seconds":%d}\n' \
        "$version" "$files_deleted" "$dirs_deleted" "$links_deleted" "$packages_cleaned" "$packages_removed" "$bytes_freed" "$(human "$bytes_freed")" "$elapsed"
}

save_log() {
    [ -n "$LOG_BUFFER" ] || return 0
    printf '%s' "$LOG_BUFFER" >>"$LOG_FILE" 2>/dev/null || return 1
    json_summary >>"$JSONL_FILE" 2>/dev/null || true
    return 0
}

animate_loader() {
    local width=30 pos=0 dir=1 bar i
    while :; do
        bar=""
        for ((i = 0; i < width; i++)); do
            if [ "$i" -eq "$pos" ]; then
                bar="${bar}█"
            else
                bar="${bar}░"
            fi
        done
        echo -ne "\r  ${GREY}[${DARK_GREEN}${bar}${GREY}]${RESET}"
        sleep 0.05
        pos=$((pos + dir))
        if [ "$pos" -ge "$width" ] || [ "$pos" -lt 0 ]; then
            dir=$((-dir))
            pos=$((pos + dir * 2))
        fi
    done
}

run_task() {
    local label="$1"
    shift
    local out rc width=30
    out="$(mktemp "$TMP_DIR/tjc.XXXXXX" 2>/dev/null || mktemp)" || out="/dev/null"
    RUN_SCRATCH="${out##*/}"

    if [ "$JSON_OUT" -eq 1 ]; then
        "$@" >"$out" 2>&1
        rc=$?
        [ "$out" != "/dev/null" ] && rm -f "$out"
        RUN_SCRATCH=""
        return "$rc"
    fi

    echo -ne "\n${WHITE}  ▶ ${label}${RESET}\n"
    if [ "${QUIET:-0}" != "1" ]; then
        animate_loader &
        LOADER_PID=$!
    else
        LOADER_PID=""
    fi

    "$@" >"$out" 2>&1
    rc=$?
    if [ -n "${LOADER_PID:-}" ]; then
        kill "$LOADER_PID" 2>/dev/null || true
        wait "$LOADER_PID" 2>/dev/null || true
    fi
    LOADER_PID=""
    RUN_SCRATCH=""

    echo -ne "\r  ${GREY}[${DARK_GREEN}"
    printf '█%.0s' $(seq 1 "$width")
    echo -e "${GREY}]${RESET} done"

    cat "$out"
    [ "$out" != "/dev/null" ] && rm -f "$out"
    return "$rc"
}

prune_find() {
    local base="$1"
    shift
    find "$base" \
        \( -path '*/node_modules' -o -path '*/node_modules/*' \
        -o -path '*/.git' -o -path '*/.git/*' \
        -o -path '*/.cargo' -o -path '*/.cargo/*' \
        -o -path '*/.npm' -o -path '*/.npm/*' \
        -o -path '*/.local/share/opencode/snapshot' \
        -o -path '*/.local/share/opencode/snapshot/*' \) -prune \
        -o "$@" 2>/dev/null
}

is_within() {
    case "$1" in
    "$2" | "$2"/*) return 0 ;;
    *) return 1 ;;
    esac
}

assert_safe_path() {
    local p="$1"
    case "$p" in
    '' | '/' | '/sdcard' | '/sdcard/'* | '/storage' | '/storage/'* | '/system' | '/system/'* | '/vendor' | '/vendor/'* | '/data' | '/data/' | '/data/data' | '/data/data/')
        echo "  refusing unsafe path: $p" >&2
        return 1
        ;;
    esac
    if is_within "$p" "$HOME_DIR" || is_within "$p" "$PREFIX_DIR" || is_within "$p" "$APP_CACHE_DIR"; then
        return 0
    fi
    echo "  refusing path outside Termux roots: $p" >&2
    return 1
}

delete_paths() {
    local count=0 p
    while IFS= read -r -d '' p; do
        if assert_safe_path "$p"; then
            rm -rf -- "$p" 2>/dev/null && count=$((count + 1))
        fi
    done
    printf '%s' "$count"
}

pycache_bytes() {
    prune_find "$HOME_DIR" -type f -path '*/__pycache__/*' -printf '%s\n' 2>/dev/null | awk '{s+=$1} END {print s+0}'
}

cores_bytes() {
    prune_find "$HOME_DIR" -type f \( -name 'core' -size +524288c -o -name 'core.*' -o -name '*.core' \) -printf '%s\n' 2>/dev/null | awk '{s+=$1} END {print s+0}'
}

clean_cache() {
    local before after count1 count2 freed
    before=$(($(dir_bytes "$CACHE_DIR") + $(dir_bytes "$PREFIX_DIR/var/cache")))
    count1=$(find "$CACHE_DIR" -type f -delete -print 2>/dev/null | wc -l)
    count2=$(find "$PREFIX_DIR/var/cache" -type f -delete -print 2>/dev/null | wc -l)
    after=$(($(dir_bytes "$CACHE_DIR") + $(dir_bytes "$PREFIX_DIR/var/cache")))
    freed=$((before > after ? before - after : 0))
    files_deleted=$((files_deleted + count1 + count2))
    bytes_freed=$((bytes_freed + freed))
    log_msg "cache: ${count1} home-cache + ${count2} app-cache files, freed $(human "$freed")"
    echo -e "  ${WHITE}└─ ${count1} cache files, ${count2} app cache files — freed $(human "$freed")${RESET}"
}

clean_cached_packages() {
    if ! command -v apt-get &>/dev/null && ! command -v apt &>/dev/null; then
        log_msg "cached packages: apt not installed, skipped"
        echo -e "  ${WHITE}└─ apt not installed — skipped${RESET}"
        return 0
    fi
    if command -v apt-get &>/dev/null; then
        apt-get clean 2>/dev/null
        apt-get autoclean -y 2>/dev/null
    else
        apt clean 2>/dev/null
        apt autoclean -y 2>/dev/null
    fi
    packages_cleaned=$((packages_cleaned + 1))
    log_msg "cached packages: apt cache cleared (+autoclean)"
    echo -e "  ${WHITE}└─ Package cache cleared${RESET}"
}

remove_unused_packages() {
    if ! command -v apt-get &>/dev/null && ! command -v apt &>/dev/null; then
        log_msg "unused packages: apt not installed, skipped"
        echo -e "  ${WHITE}└─ apt not installed — skipped${RESET}"
        return 0
    fi
    local sim count
    if command -v apt-get &>/dev/null; then
        sim=$(apt-get -s autoremove 2>&1)
    else
        sim=$(apt -s autoremove 2>&1)
    fi
    count=$(printf '%s' "$sim" | grep -oE '[0-9]+ to remove' | grep -oE '^[0-9]+' | head -n 1)
    count=${count:-0}
    if [ "$count" -eq 0 ]; then
        log_msg "unused packages: nothing to autoremove"
        echo -e "  ${WHITE}└─ No unused packages${RESET}"
        return 0
    fi
    if command -v apt-get &>/dev/null; then
        apt-get autoremove -y >/dev/null 2>&1
    else
        apt autoremove -y >/dev/null 2>&1
    fi
    packages_removed=$((packages_removed + count))
    log_msg "unused packages: autoremove finished, ~${count} removed"
    echo -e "  ${WHITE}└─ Autoremove finished (~${count} packages)${RESET}"
}

clean_temp_files() {
    local before after count freed age_args=()
    [ "$MAX_AGE_DAYS" -gt 0 ] && age_args=(-mtime "+$MAX_AGE_DAYS")
    before=$(dir_bytes "$HOME_DIR/tmp")
    count=$(find -L "$HOME_DIR/tmp" -type f "${age_args[@]}" ! -name "${RUN_SCRATCH:-tjc.none}" -delete -print 2>/dev/null | wc -l)
    after=$(dir_bytes "$HOME_DIR/tmp")
    freed=$((before > after ? before - after : 0))
    files_deleted=$((files_deleted + count))
    bytes_freed=$((bytes_freed + freed))
    log_msg "temp: ${count} files, freed $(human "$freed")"
    echo -e "  ${WHITE}└─ ${count} temp files removed — freed $(human "$freed")${RESET}"
}

clean_temp_backup_files() {
    local count age_args=()
    [ "$MAX_AGE_DAYS" -gt 0 ] && age_args=(-mtime "+$MAX_AGE_DAYS")
    count=$(prune_find "$HOME_DIR" -type f -name '*.bak' "${age_args[@]}" -print0 | delete_paths)
    files_deleted=$((files_deleted + count))
    log_msg "backup: ${count} *.bak files"
    echo -e "  ${WHITE}└─ ${count} backup files removed${RESET}"
}

clean_unnecessary_logs() {
    local count=0 n d age_args=()
    [ "$MAX_AGE_DAYS" -gt 0 ] && age_args=(-mtime "+$MAX_AGE_DAYS")
    for d in "$CACHE_DIR" "$TMP_DIR" "$PREFIX_DIR/var/log" "$HOME_DIR/tmp"; do
        [ -d "$d" ] || continue
        n=$(find "$d" -type f -name '*.log' "${age_args[@]}" -delete -print 2>/dev/null | wc -l)
        count=$((count + n))
    done
    n=$(find "$HOME_DIR" -maxdepth 1 -type f -name '*.log' "${age_args[@]}" -delete -print 2>/dev/null | wc -l)
    count=$((count + n))
    files_deleted=$((files_deleted + count))
    log_msg "logs: ${count} scoped *.log files (cache/tmp/top-level only)"
    echo -e "  ${WHITE}└─ ${count} log files removed (scoped: cache/tmp/top-level)${RESET}"
}

clean_dirs() {
    local name="$1"
    shift
    local before=0 after=0 freed d
    for d in "$@"; do
        [ -d "$d" ] && before=$((before + $(dir_bytes "$d")))
    done
    if [ "$before" -le 0 ]; then
        echo -e "  ${WHITE}└─ ${name}: nothing cached${RESET}"
        return 0
    fi
    for d in "$@"; do
        [ -d "$d" ] || continue
        assert_safe_path "$d" || continue
        find "$d" -mindepth 1 -delete 2>/dev/null
    done
    for d in "$@"; do
        [ -d "$d" ] && after=$((after + $(dir_bytes "$d")))
    done
    freed=$((before > after ? before - after : 0))
    bytes_freed=$((bytes_freed + freed))
    log_msg "${name} cache: freed $(human "$freed")"
    echo -e "  ${WHITE}└─ ${name}: freed $(human "$freed")${RESET}"
}

clean_pm_cache() {
    local name="$1" dir="$2" clean_cmd="${3:-}"
    local before after freed
    before=$(dir_bytes "$dir")
    if [ "$before" -le 0 ]; then
        echo -e "  ${WHITE}└─ ${name}: nothing cached${RESET}"
        return 0
    fi
    assert_safe_path "$dir" || return 0
    if [ -n "$clean_cmd" ]; then
        # shellcheck disable=SC2086
        eval "$clean_cmd" >/dev/null 2>&1 || find "$dir" -mindepth 1 -delete 2>/dev/null
    else
        find "$dir" -mindepth 1 -delete 2>/dev/null
    fi
    after=$(dir_bytes "$dir")
    freed=$((before > after ? before - after : 0))
    bytes_freed=$((bytes_freed + freed))
    log_msg "${name} cache: freed $(human "$freed")"
    echo -e "  ${WHITE}└─ ${name}: freed $(human "$freed")${RESET}"
}

clean_npm_cache() {
    clean_pm_cache "npm" "$HOME_DIR/.npm/_cacache" "npm cache clean --force"
    clean_dirs "npx" "$HOME_DIR/.npm/_npx"
}

clean_bun_cache() {
    clean_pm_cache "bun" "$HOME_DIR/.bun/install/cache" "bun pm cache rm"
}

clean_pip_cache() {
    if command -v pip &>/dev/null; then
        clean_pm_cache "pip" "$CACHE_DIR/pip" "pip cache purge"
    else
        clean_dirs "pip" "$CACHE_DIR/pip"
    fi
    if command -v uv &>/dev/null; then
        clean_pm_cache "uv" "$CACHE_DIR/uv" "uv cache clean"
    else
        clean_dirs "uv" "$CACHE_DIR/uv"
    fi
}

clean_poetry_cache() {
    clean_dirs "poetry" "$CACHE_DIR/pypoetry"
}

clean_cargo_cache() {
    clean_dirs "cargo" "$HOME_DIR/.cargo/registry/src" "$HOME_DIR/.cargo/registry/cache"
}

clean_cargo_git() {
    clean_dirs "cargo git" "$HOME_DIR/.cargo/git/db" "$HOME_DIR/.cargo/git/checkouts"
}

clean_rustup() {
    clean_dirs "rustup" "$HOME_DIR/.rustup/downloads" "$HOME_DIR/.rustup/tmp"
}

clean_go_cache() {
    local cache_cmd="" mod_cmd=""
    if command -v go &>/dev/null; then
        cache_cmd="go clean -cache -testcache -fuzzcache"
        mod_cmd="go clean -modcache"
    fi
    clean_pm_cache "go build cache" "$CACHE_DIR/go-build" "$cache_cmd"
    clean_pm_cache "go mod cache" "$HOME_DIR/go/pkg/mod" "$mod_cmd"
}

clean_pnpm_cache() {
    local cmd=""
    command -v pnpm &>/dev/null && cmd="pnpm store prune"
    clean_pm_cache "pnpm" "$HOME_DIR/.pnpm-store" "$cmd"
    clean_pm_cache "pnpm store" "$HOME_DIR/.local/share/pnpm/store" "$cmd"
}

clean_yarn_cache() {
    clean_pm_cache "yarn" "$CACHE_DIR/yarn"
    clean_pm_cache "yarn berry" "$HOME_DIR/.yarn/berry/cache"
    clean_pm_cache "yarn legacy" "$HOME_DIR/.yarn-cache"
}

clean_gradle_cache() {
    clean_dirs "gradle" "$HOME_DIR/.gradle/caches" "$HOME_DIR/.gradle/daemon"
}

clean_maven_cache() {
    clean_dirs "maven" "$HOME_DIR/.m2/repository"
}

clean_playwright_cache() {
    clean_dirs "playwright" "$CACHE_DIR/ms-playwright"
}

clean_puppeteer_cache() {
    clean_dirs "puppeteer" "$CACHE_DIR/puppeteer"
}

clean_cypress_cache() {
    clean_dirs "cypress" "$CACHE_DIR/Cypress"
}

clean_electron_cache() {
    clean_dirs "electron" "$CACHE_DIR/electron"
}

clean_node_gyp_cache() {
    clean_dirs "node-gyp" "$CACHE_DIR/node-gyp"
}

clean_node_compile_cache() {
    clean_dirs "node compile" "$TMP_DIR/node-compile-cache" "$CACHE_DIR/node-compile-cache"
}

clean_deno_cache() {
    clean_dirs "deno" "$CACHE_DIR/deno"
}

clean_composer_cache() {
    clean_dirs "composer" "$CACHE_DIR/composer"
}

clean_nuget_cache() {
    clean_dirs "nuget" "$HOME_DIR/.nuget/packages" "$HOME_DIR/.local/share/NuGet/v3-cache"
}

clean_conda_cache() {
    clean_dirs "conda" "$HOME_DIR/miniconda3/pkgs" "$HOME_DIR/anaconda3/pkgs" "$HOME_DIR/miniforge3/pkgs"
}

clean_huggingface_cache() {
    clean_dirs "huggingface" "$CACHE_DIR/huggingface"
}

clean_termux_app_cache() {
    clean_dirs "termux app" "$APP_CACHE_DIR"
}

clean_pycache() {
    local b a f count=0 p
    b=$(pycache_bytes)
    while IFS= read -r -d '' p; do
        if [ -d "$p" ] && assert_safe_path "$p"; then
            rm -rf "$p" && count=$((count + 1))
        fi
    done < <(prune_find "$HOME_DIR" -type d -name '__pycache__' -print0 2>/dev/null)
    a=$(pycache_bytes)
    f=$((b > a ? b - a : 0))
    dirs_deleted=$((dirs_deleted + count))
    bytes_freed=$((bytes_freed + f))
    log_msg "pycache: ${count} __pycache__ dirs, freed $(human "$f")"
    echo -e "  ${WHITE}└─ ${count} __pycache__ directories — freed $(human "$f")${RESET}"
}

clean_cores() {
    local before after count freed
    before=$(cores_bytes)
    count=$(prune_find "$HOME_DIR" -type f \( -name 'core' -size +524288c -o -name 'core.*' -o -name '*.core' \) -print0 | delete_paths)
    after=$(cores_bytes)
    freed=$((before > after ? before - after : 0))
    files_deleted=$((files_deleted + count))
    bytes_freed=$((bytes_freed + freed))
    log_msg "cores: ${count} crash dumps, freed $(human "$freed")"
    echo -e "  ${WHITE}└─ ${count} core dump files — freed $(human "$freed")${RESET}"
}

clean_broken_links() {
    local count
    count=$(prune_find "$HOME_DIR" -xtype l -print0 | delete_paths)
    links_deleted=$((links_deleted + count))
    log_msg "dangling links: ${count}"
    echo -e "  ${WHITE}└─ ${count} dangling symlinks removed${RESET}"
}

clean_empty_dirs() {
    local count
    count=$(find "$HOME_DIR" -mindepth 3 \
        \( -path '*/node_modules' -o -path '*/node_modules/*' \
        -o -path '*/.git' -o -path '*/.git/*' \
        -o -path '*/.cargo' -o -path '*/.cargo/*' \
        -o -path '*/.npm' -o -path '*/.npm/*' \
        -o -path '*/.gradle' -o -path '*/.gradle/*' \
        -o -path '*/go' -o -path '*/go/*' \
        -o -path '*/.local/share/opencode/snapshot' \
        -o -path '*/.local/share/opencode/snapshot/*' \) -prune \
        -o -type d -empty -print0 2>/dev/null | delete_paths)
    dirs_deleted=$((dirs_deleted + count))
    log_msg "empty dirs: ${count} (depth>=3)"
    echo -e "  ${WHITE}└─ ${count} empty directories removed (depth>=3)${RESET}"
}

estimate() {
    local age_args=()
    [ "$MAX_AGE_DAYS" -gt 0 ] && age_args=(-mtime "+$MAX_AGE_DAYS")
    case "$1" in
    backup) prune_find "$HOME_DIR" -type f -name '*.bak' "${age_args[@]}" -printf '%s\n' 2>/dev/null | awk '{s+=$1} END {print s+0}' ;;
    cache) echo $(($(dir_bytes "$CACHE_DIR") + $(dir_bytes "$PREFIX_DIR/var/cache"))) ;;
    aptcache) echo 0 ;;
    logs) {
        for d in "$CACHE_DIR" "$TMP_DIR" "$PREFIX_DIR/var/log" "$HOME_DIR/tmp"; do [ -d "$d" ] && find "$d" -type f -name '*.log' "${age_args[@]}" -printf '%s\n' 2>/dev/null; done
        find "$HOME_DIR" -maxdepth 1 -type f -name '*.log' "${age_args[@]}" -printf '%s\n' 2>/dev/null
    } | awk '{s+=$1} END {print s+0}' ;;
    temp) find -L "$HOME_DIR/tmp" -type f "${age_args[@]}" -printf '%s\n' 2>/dev/null | awk '{s+=$1} END {print s+0}' ;;
    unused) echo 0 ;;
    pycache) pycache_bytes ;;
    cores) cores_bytes ;;
    brokenlinks | emptydirs) echo 0 ;;
    pip) echo $(($(dir_bytes "$CACHE_DIR/pip") + $(dir_bytes "$CACHE_DIR/uv"))) ;;
    poetry) dir_bytes "$CACHE_DIR/pypoetry" ;;
    npm) echo $(($(dir_bytes "$HOME_DIR/.npm/_cacache") + $(dir_bytes "$HOME_DIR/.npm/_npx"))) ;;
    bun) dir_bytes "$HOME_DIR/.bun/install/cache" ;;
    pnpm) echo $(($(dir_bytes "$HOME_DIR/.pnpm-store") + $(dir_bytes "$HOME_DIR/.local/share/pnpm/store"))) ;;
    yarn) echo $(($(dir_bytes "$CACHE_DIR/yarn") + $(dir_bytes "$HOME_DIR/.yarn/berry/cache") + $(dir_bytes "$HOME_DIR/.yarn-cache"))) ;;
    node-gyp) dir_bytes "$CACHE_DIR/node-gyp" ;;
    node-compile) echo $(($(dir_bytes "$TMP_DIR/node-compile-cache") + $(dir_bytes "$CACHE_DIR/node-compile-cache"))) ;;
    cargo) echo $(($(dir_bytes "$HOME_DIR/.cargo/registry/src") + $(dir_bytes "$HOME_DIR/.cargo/registry/cache"))) ;;
    cargo-git) echo $(($(dir_bytes "$HOME_DIR/.cargo/git/db") + $(dir_bytes "$HOME_DIR/.cargo/git/checkouts"))) ;;
    rustup) echo $(($(dir_bytes "$HOME_DIR/.rustup/downloads") + $(dir_bytes "$HOME_DIR/.rustup/tmp"))) ;;
    go) echo $(($(dir_bytes "$CACHE_DIR/go-build") + $(dir_bytes "$HOME_DIR/go/pkg/mod"))) ;;
    gradle) echo $(($(dir_bytes "$HOME_DIR/.gradle/caches") + $(dir_bytes "$HOME_DIR/.gradle/daemon"))) ;;
    maven) dir_bytes "$HOME_DIR/.m2/repository" ;;
    playwright) dir_bytes "$CACHE_DIR/ms-playwright" ;;
    puppeteer) dir_bytes "$CACHE_DIR/puppeteer" ;;
    cypress) dir_bytes "$CACHE_DIR/Cypress" ;;
    electron) dir_bytes "$CACHE_DIR/electron" ;;
    deno) dir_bytes "$CACHE_DIR/deno" ;;
    composer) dir_bytes "$CACHE_DIR/composer" ;;
    nuget) echo $(($(dir_bytes "$HOME_DIR/.nuget/packages") + $(dir_bytes "$HOME_DIR/.local/share/NuGet/v3-cache"))) ;;
    conda) echo $(($(dir_bytes "$HOME_DIR/miniconda3/pkgs") + $(dir_bytes "$HOME_DIR/anaconda3/pkgs") + $(dir_bytes "$HOME_DIR/miniforge3/pkgs"))) ;;
    huggingface) dir_bytes "$CACHE_DIR/huggingface" ;;
    termuxapp) dir_bytes "$APP_CACHE_DIR" ;;
    *) echo 0 ;;
    esac
}

ALL_KEYS=(backup cache aptcache logs temp unused pycache pip poetry npm bun pnpm yarn node-gyp node-compile cargo cargo-git rustup go gradle maven playwright puppeteer cypress electron deno composer nuget conda huggingface termuxapp cores brokenlinks emptydirs)

key_group() {
    case "$1" in
    backup | cache | aptcache | logs | temp | unused | termuxapp) echo "system" ;;
    pycache | pip | poetry) echo "python" ;;
    npm | bun | pnpm | yarn | node-gyp | node-compile) echo "node" ;;
    cargo | cargo-git | rustup | go) echo "rust/go" ;;
    gradle | maven) echo "jvm" ;;
    playwright | puppeteer | cypress | electron) echo "browser" ;;
    deno | composer | nuget | conda | huggingface) echo "other" ;;
    cores | brokenlinks | emptydirs) echo "files" ;;
    *) echo "other" ;;
    esac
}

key_label() {
    case "$1" in
    backup) echo "Clean backup files" ;;
    cache) echo "Clean cache files" ;;
    aptcache) echo "Clean cached packages" ;;
    logs) echo "Clean log files" ;;
    temp) echo "Clean temporary files" ;;
    unused) echo "Remove unused packages" ;;
    pycache) echo "Clean Python bytecode (__pycache__)" ;;
    pip) echo "Clean pip/uv cache" ;;
    poetry) echo "Clean Poetry cache" ;;
    npm) echo "Clean npm cache" ;;
    bun) echo "Clean bun cache" ;;
    pnpm) echo "Clean pnpm store" ;;
    yarn) echo "Clean yarn cache" ;;
    node-gyp) echo "Clean node-gyp cache" ;;
    node-compile) echo "Clean Node compile cache" ;;
    cargo) echo "Clean cargo registry cache" ;;
    cargo-git) echo "Clean cargo git cache" ;;
    rustup) echo "Clean rustup download cache" ;;
    go) echo "Clean Go build/mod cache" ;;
    gradle) echo "Clean gradle caches" ;;
    maven) echo "Clean maven repository" ;;
    playwright) echo "Clean Playwright browsers" ;;
    puppeteer) echo "Clean Puppeteer browsers" ;;
    cypress) echo "Clean Cypress cache" ;;
    electron) echo "Clean Electron downloads" ;;
    deno) echo "Clean Deno cache" ;;
    composer) echo "Clean Composer cache" ;;
    nuget) echo "Clean NuGet cache" ;;
    conda) echo "Clean Conda package cache" ;;
    huggingface) echo "Clean Hugging Face cache" ;;
    termuxapp) echo "Clean Termux app cache" ;;
    cores) echo "Clean core dump files" ;;
    brokenlinks) echo "Remove dangling symlinks" ;;
    emptydirs) echo "Remove empty directories" ;;
    esac
}

target_dirs() {
    case "$1" in
    backup) echo "  \$HOME (recursive, *.bak)" ;;
    cache) printf '  %s\n  %s\n' "$CACHE_DIR" "$PREFIX_DIR/var/cache" ;;
    aptcache) echo "  apt cache (via apt-get clean/autoclean)" ;;
    logs) printf "  %s\n  %s\n  %s\n  %s\n  \\$HOME/*.log\n" "$CACHE_DIR" "$TMP_DIR" "$PREFIX_DIR/var/log" "$HOME_DIR/tmp" ;;
    temp) echo "  \$HOME/tmp" ;;
    unused) echo "  apt autoremove (simulated first)" ;;
    pycache) echo "  \$HOME (recursive, __pycache__)" ;;
    pip) printf '  %s\n  %s\n' "$CACHE_DIR/pip" "$CACHE_DIR/uv" ;;
    poetry) echo "  $CACHE_DIR/pypoetry" ;;
    npm) printf '  %s\n  %s\n' "$HOME_DIR/.npm/_cacache" "$HOME_DIR/.npm/_npx" ;;
    bun) echo "  $HOME_DIR/.bun/install/cache" ;;
    pnpm) printf '  %s\n  %s\n' "$HOME_DIR/.pnpm-store" "$HOME_DIR/.local/share/pnpm/store" ;;
    yarn) printf '  %s\n  %s\n  %s\n' "$CACHE_DIR/yarn" "$HOME_DIR/.yarn/berry/cache" "$HOME_DIR/.yarn-cache" ;;
    node-gyp) echo "  $CACHE_DIR/node-gyp" ;;
    node-compile) printf '  %s\n  %s\n' "$TMP_DIR/node-compile-cache" "$CACHE_DIR/node-compile-cache" ;;
    cargo) printf '  %s\n  %s\n' "$HOME_DIR/.cargo/registry/src" "$HOME_DIR/.cargo/registry/cache" ;;
    cargo-git) printf '  %s\n  %s\n' "$HOME_DIR/.cargo/git/db" "$HOME_DIR/.cargo/git/checkouts" ;;
    rustup) printf '  %s\n  %s\n' "$HOME_DIR/.rustup/downloads" "$HOME_DIR/.rustup/tmp" ;;
    go) printf '  %s\n  %s\n' "$CACHE_DIR/go-build" "$HOME_DIR/go/pkg/mod" ;;
    gradle) printf '  %s\n  %s\n' "$HOME_DIR/.gradle/caches" "$HOME_DIR/.gradle/daemon" ;;
    maven) echo "  $HOME_DIR/.m2/repository" ;;
    playwright) echo "  $CACHE_DIR/ms-playwright" ;;
    puppeteer) echo "  $CACHE_DIR/puppeteer" ;;
    cypress) echo "  $CACHE_DIR/Cypress" ;;
    electron) echo "  $CACHE_DIR/electron" ;;
    deno) echo "  $CACHE_DIR/deno" ;;
    composer) echo "  $CACHE_DIR/composer" ;;
    nuget) printf '  %s\n  %s\n' "$HOME_DIR/.nuget/packages" "$HOME_DIR/.local/share/NuGet/v3-cache" ;;
    conda) printf '  %s\n  %s\n  %s\n' "$HOME_DIR/miniconda3/pkgs" "$HOME_DIR/anaconda3/pkgs" "$HOME_DIR/miniforge3/pkgs" ;;
    huggingface) echo "  $CACHE_DIR/huggingface" ;;
    termuxapp) echo "  $APP_CACHE_DIR" ;;
    cores) echo "  \$HOME (recursive, core/core.*/*.core)" ;;
    brokenlinks) echo "  \$HOME (recursive, broken symlinks)" ;;
    emptydirs) echo "  \$HOME (depth>=3, empty dirs)" ;;
    esac
}

menu_options() {
    local k label est
    for k in "${ALL_KEYS[@]}"; do
        label=$(key_label "$k")
        case "$k" in
        aptcache | unused | brokenlinks | emptydirs) printf '%s\t%s\n' "$k" "$label" ;;
        *)
            est=$(estimate "$k")
            printf '%s\t%s (%s)\n' "$k" "$label" "$(human "$est")"
            ;;
        esac
    done
}

run_key() {
    case "$1" in
    backup) run_task "Cleaning backup files" clean_temp_backup_files ;;
    cache) run_task "Cleaning cache files" clean_cache ;;
    aptcache) run_task "Cleaning cached packages" clean_cached_packages ;;
    logs) run_task "Cleaning log files" clean_unnecessary_logs ;;
    temp) run_task "Cleaning temporary files" clean_temp_files ;;
    unused) run_task "Removing unused packages" remove_unused_packages ;;
    pycache) run_task "Cleaning Python bytecode" clean_pycache ;;
    pip) run_task "Cleaning pip/uv cache" clean_pip_cache ;;
    poetry) run_task "Cleaning Poetry cache" clean_poetry_cache ;;
    npm) run_task "Cleaning npm cache" clean_npm_cache ;;
    bun) run_task "Cleaning bun cache" clean_bun_cache ;;
    pnpm) run_task "Cleaning pnpm store" clean_pnpm_cache ;;
    yarn) run_task "Cleaning yarn cache" clean_yarn_cache ;;
    node-gyp) run_task "Cleaning node-gyp cache" clean_node_gyp_cache ;;
    node-compile) run_task "Cleaning Node compile cache" clean_node_compile_cache ;;
    cargo) run_task "Cleaning cargo registry cache" clean_cargo_cache ;;
    cargo-git) run_task "Cleaning cargo git cache" clean_cargo_git ;;
    rustup) run_task "Cleaning rustup cache" clean_rustup ;;
    go) run_task "Cleaning Go caches" clean_go_cache ;;
    gradle) run_task "Cleaning gradle caches" clean_gradle_cache ;;
    maven) run_task "Cleaning maven repository" clean_maven_cache ;;
    playwright) run_task "Cleaning Playwright browsers" clean_playwright_cache ;;
    puppeteer) run_task "Cleaning Puppeteer browsers" clean_puppeteer_cache ;;
    cypress) run_task "Cleaning Cypress cache" clean_cypress_cache ;;
    electron) run_task "Cleaning Electron downloads" clean_electron_cache ;;
    deno) run_task "Cleaning Deno cache" clean_deno_cache ;;
    composer) run_task "Cleaning Composer cache" clean_composer_cache ;;
    nuget) run_task "Cleaning NuGet cache" clean_nuget_cache ;;
    conda) run_task "Cleaning Conda cache" clean_conda_cache ;;
    huggingface) run_task "Cleaning Hugging Face cache" clean_huggingface_cache ;;
    termuxapp) run_task "Cleaning Termux app cache" clean_termux_app_cache ;;
    cores) run_task "Cleaning core dumps" clean_cores ;;
    brokenlinks) run_task "Removing dangling symlinks" clean_broken_links ;;
    emptydirs) run_task "Removing empty directories" clean_empty_dirs ;;
    *) echo -e "${RED}Unknown category: $1${RESET}" ;;
    esac
}

build_label_map() {
    local k line
    unset LABEL_TO_KEY
    declare -gA LABEL_TO_KEY=()
    for k in "${ALL_KEYS[@]}"; do
        line=$(key_label "$k")
        LABEL_TO_KEY["$line"]="$k"
    done
}

key_for() {
    build_label_map
    local key="${LABEL_TO_KEY[$1]:-}"
    if [ -z "$key" ]; then
        local bare="${1% (*}"
        key="${LABEL_TO_KEY[$bare]:-}"
    fi
    printf '%s' "$key"
}

key_allowlisted() {
    case "$1" in
    backup | cache | aptcache | logs | temp | unused | pycache | pip | poetry | npm | bun | pnpm | yarn | node-gyp | node-compile | cargo | cargo-git | rustup | go | gradle | maven | playwright | puppeteer | cypress | electron | deno | composer | nuget | conda | huggingface | termuxapp | cores | brokenlinks | emptydirs) return 0 ;;
    *) return 1 ;;
    esac
}

resolve_key() {
    local key
    key=$(key_for "$1")
    if [ -n "$key" ]; then
        printf '%s' "$key"
    elif key_allowlisted "$1"; then
        printf '%s' "$1"
    fi
}

show_preview() {
    local key size
    key=$(resolve_key "$1")
    if [ -z "$key" ]; then
        echo "unknown category: $1" >&2
        return 2
    fi
    size=$(estimate "$key")
    echo -e "${WHITE}  $(key_label "$key")${RESET}"
    echo -e "${GREY}  reclaimable: $(human "$size")${RESET}"
    echo -e "${GREY}  targets:${RESET}"
    target_dirs "$key"
}

list_categories() {
    local k
    for k in "${ALL_KEYS[@]}"; do
        printf '  %-14s %-8s %s\n' "$k" "$(key_group "$k")" "$(key_label "$k")"
    done
}

fzf_menu() {
    if ! command -v fzf &>/dev/null; then
        echo -e "${RED}fzf is not installed. Install with: pkg install fzf${RESET}"
        exit 1
    fi

    local selected self_q
    self_q=$(printf '%q' "$0")
    selected=$(menu_options | fzf \
        --multi \
        --cycle \
        --no-input \
        --delimiter=$'\t' \
        --with-nth=2.. \
        --header="            ┌─────────┐     ┌─────────┐
          ──────│ [▓▓▓▓▓▓▓▓░░░░░] │──────
    ─────────── │   TΞRMUX JΞNK   │ ───────────
    ─────────── │  C L E A N E R  │ ───────────
          ──────│ [░░░░░▓▓▓▓▓▓▓▓] │──────
            └─────────┘     └─────────┘" \
        --footer="  ↑↓ move · tab select · ctrl-a all · ctrl-d none · ctrl-p preview · enter run · esc quit" \
        --height=60% \
        --reverse \
        --border=rounded \
        --margin=1,2 \
        --color=border:#ffffff,header:#25BE6A,info:white,pointer:#25BE6A,marker:#5FAFFF,footer:#25BE6A \
        --bind="ctrl-a:select-all" \
        --bind="ctrl-d:deselect-all" \
        --bind="ctrl-p:toggle-preview" \
        --preview="$self_q --preview {1}" \
        --preview-window="right,45%,border-left,wrap")

    if [ -z "$selected" ]; then
        echo -e "\n${DARK_GREEN}  No options selected. Run again and use Tab to select.${RESET}"
        exit 0
    fi
    printf '%s\n' "$selected"
}

show_summary() {
    local freed elapsed
    freed=$(human "$bytes_freed")
    elapsed=$(($(date +%s) - start_time))
    if [ "$JSON_OUT" -eq 1 ]; then
        json_summary
        log_msg "SUMMARY files=$files_deleted dirs=$dirs_deleted links=$links_deleted cleaned=$packages_cleaned removed=~$packages_removed freed=$freed"
        return 0
    fi
    echo -e "\n${RED}╔══════════════════════════════════════╗${RESET}"
    printf "${RED}║${WHITE}  %-22s ${GREEN}%10s${WHITE}   ${RED}║${RESET}\n" "Files deleted:" "$files_deleted"
    printf "${RED}║${WHITE}  %-22s ${GREEN}%10s${WHITE}   ${RED}║${RESET}\n" "Dirs removed:" "$dirs_deleted"
    printf "${RED}║${WHITE}  %-22s ${GREEN}%10s${WHITE}   ${RED}║${RESET}\n" "Dangling links:" "$links_deleted"
    printf "${RED}║${WHITE}  %-22s ${GREEN}%10s${WHITE}   ${RED}║${RESET}\n" "Packages cleaned:" "$packages_cleaned"
    printf "${RED}║${WHITE}  %-22s ${GREEN}%10s${WHITE}   ${RED}║${RESET}\n" "Packages removed:" "~$packages_removed"
    printf "${RED}║${WHITE}  %-22s ${GREEN}%10s${WHITE}   ${RED}║${RESET}\n" "Space freed:" "$freed"
    printf "${RED}║${WHITE}  %-22s ${GREEN}%8ss${WHITE}   ${RED}║${RESET}\n" "Time taken:" "$elapsed"
    echo -e "${RED}╚══════════════════════════════════════╝${RESET}"
    log_msg "SUMMARY files=$files_deleted dirs=$dirs_deleted links=$links_deleted cleaned=$packages_cleaned removed=~$packages_removed freed=$freed"
}

show_info() {
    echo -e "\n${WHITE}  Termux disk overview (largest first)${RESET}"
    printf "  ${GREY}%-32s %12s${RESET}\n" "Path" "Size"
    local d results=""
    for d in "$HOME_DIR"/* "$HOME_DIR"/.[!.]*; do
        [ -d "$d" ] || continue
        results+="$(dir_bytes "$d")"$'\t'"$d"$'\n'
    done
    for d in "$PREFIX_DIR/var" "$PREFIX_DIR/lib"; do
        if [ -d "$d" ]; then
            results+="$(dir_bytes "$d")"$'\t'"$d"$'\n'
        fi
    done
    printf '%s' "$results" | sort -rn | head -n 15 | while IFS=$'\t' read -r size path; do
        printf "  %-32s %12s\n" "$path" "$(human "$size")"
    done
    echo ""
    df -h "$HOME_DIR" 2>/dev/null | tail -n 1 | awk '{printf "  Disk: used %s of %s (%s used)\n", $3, $2, $5}'
}

show_history() {
    if [ ! -f "$LOG_FILE" ]; then
        echo -e "${GREY}  No cleanup history yet.${RESET}"
        return 0
    fi
    echo -e "\n${WHITE}  Recent cleanup runs (last 20):${RESET}"
    grep 'SUMMARY' "$LOG_FILE" 2>/dev/null | tail -n 20
}

usage() {
    cat <<EOF
Termux-Junk-Cleaner $version — maintained fork by $author (orig. $original_author)

Usage: $(basename "$0") [OPTIONS]

  (no args)      Interactive fzf menu (sizes + preview per option)
  --all          Run every cleanup (asks for confirmation unless --yes)
  --only k1,k2   Run only these categories (see keys below)
  --exclude e1   Categories to skip when using --all
  --dry-run      Show reclaimable sizes per category, delete nothing
  --info         Analyze disk: biggest dirs + filesystem usage
  --history      Show recent cleanup summaries
  --list         List every category key, group and label
  --older-than N Only delete files older than N days (logs/temp/backups)
  --json         Machine-readable output (dry-run and summary)
  --no-color     Disable ANSI colors
  --quiet        Skip the loader animation
  --yes          Skip the confirmation prompt
  --force        Bypass the Termux safety check
  --help         Show this help
  --version      Print version

Category keys:
  system  backup cache aptcache logs temp unused termuxapp
  python  pycache pip poetry
  node    npm bun pnpm yarn node-gyp node-compile
  rustgo  cargo cargo-git rustup go
  jvm     gradle maven
  browser playwright puppeteer cypress electron
  other   deno composer nuget conda huggingface
  files   cores brokenlinks emptydirs

Legacy flags:  -c cache  -p cached pkgs  -n autoremove  -t temp
               -b backups  -l logs

Examples:
  $(basename "$0") --dry-run
  $(basename "$0") --all --yes
  $(basename "$0") -c -t
  $(basename "$0") --only npm,cargo --yes
  $(basename "$0") --all --exclude gradle,maven
  $(basename "$0") --only logs,temp --older-than 30 --yes
  $(basename "$0") --dry-run --json
EOF
}

keylist_to_array() {
    local spec="$1" dest_ref="$2" item
    local -n dest="$dest_ref"
    if [ -n "$spec" ]; then
        IFS=',' read -ra _items <<<"$spec"
        for item in "${_items[@]}"; do
            item="${item//[[:space:]]/}"
            [ -n "$item" ] && dest+=("$item")
        done
    fi
}

ensure_termux() {
    if [ "$(uname -o 2>/dev/null || echo unknown)" = "Android" ] || [ "${PREFIX:-}" = "/data/data/com.termux/files/usr" ]; then
        return 0
    fi
    if [ "$FORCE_ENABLED" -eq 1 ]; then
        log_msg "warn: running outside Termux because --force was given"
        return 0
    fi
    echo -e "${RED}This tool is Termux-only. On other systems paths differ. Re-run with --force to override.${RESET}"
    exit 1
}

LOADER_PID=""
RUN_SCRATCH=""
trap 'kill "${LOADER_PID:-}" 2>/dev/null || true' INT TERM EXIT

while [ $# -gt 0 ]; do
    case "$1" in
    --dry-run) DRY_RUN=1 ;;
    --all) RUN_ALL=1 ;;
    --yes | -y) ASSUME_YES=1 ;;
    --force) FORCE_ENABLED=1 ;;
    --info) SHOW_INFO=1 ;;
    --history) SHOW_HISTORY=1 ;;
    --list) SHOW_LIST=1 ;;
    --json) JSON_OUT=1 ;;
    --no-color) NO_COLOR=1 ;;
    --quiet) QUIET=1 ;;
    --older-than | --min-age)
        if ! [[ "${2:-}" =~ ^[0-9]+$ ]]; then
            echo -e "${RED}$1 needs a non-negative integer${RESET}"
            usage
            exit 2
        fi
        MAX_AGE_DAYS="$2"
        shift
        ;;
    --preview)
        if [ -z "${2:-}" ]; then
            echo "usage: $(basename "$0") --preview KEY" >&2
            exit 2
        fi
        show_preview "$2"
        exit $?
        ;;
    --only | --exclude)
        if [ -z "${2:-}" ]; then
            echo -e "${RED}$1 needs a comma-separated key list${RESET}"
            usage
            exit 2
        fi
        if [ "$1" = "--only" ]; then
            keylist_to_array "$2" TARGET_KEYS
        else keylist_to_array "$2" EXCLUDE_KEYS; fi
        shift
        ;;
    -[cptbl][cptbl]*)
        src="${1#-}"
        ci=0
        while [ "$ci" -lt "${#src}" ]; do
            ch="${src:$ci:1}"
            case "$ch" in
            c) TARGET_KEYS+=(cache) ;;
            p) TARGET_KEYS+=(aptcache) ;;
            n) TARGET_KEYS+=(unused) ;;
            t) TARGET_KEYS+=(temp) ;;
            b) TARGET_KEYS+=(backup) ;;
            l) TARGET_KEYS+=(logs) ;;
            *)
                echo -e "${RED}Unknown flag -$ch in $1${RESET}"
                usage
                exit 2
                ;;
            esac
            ci=$((ci + 1))
        done
        ;;
    -c) TARGET_KEYS+=(cache) ;;
    -p) TARGET_KEYS+=(aptcache) ;;
    -n) TARGET_KEYS+=(unused) ;;
    -t) TARGET_KEYS+=(temp) ;;
    -b) TARGET_KEYS+=(backup) ;;
    -l) TARGET_KEYS+=(logs) ;;
    --help | -h)
        usage
        exit 0
        ;;
    --version | --ver | -v)
        echo "Termux-Junk-Cleaner $version"
        exit 0
        ;;
    --)
        shift
        break
        ;;
    *)
        echo -e "${RED}Unknown option: $1${RESET}"
        usage
        exit 2
        ;;
    esac
    shift
done

setup_colors
ensure_termux

if [ "$SHOW_LIST" -eq 1 ]; then
    list_categories
    exit 0
fi

if [ "$SHOW_INFO" -eq 1 ]; then
    show_info
    exit 0
fi

if [ "$SHOW_HISTORY" -eq 1 ]; then
    show_history
    exit 0
fi

if [ "$DRY_RUN" -eq 1 ]; then
    if [ "$JSON_OUT" -eq 1 ]; then
        printf '{"dry_run":true,"categories":['
        first=1
        total=0
        for k in "${ALL_KEYS[@]}"; do
            case "$k" in
            aptcache | unused)
                e=0
                size="n/a"
                ;;
            brokenlinks | emptydirs)
                e=0
                size="counted"
                ;;
            *)
                e=$(estimate "$k")
                size=$(human "$e")
                ;;
            esac
            total=$((total + e))
            [ "$first" -eq 1 ] || printf ','
            first=0
            printf '{"key":"%s","label":"%s","bytes":%d,"size":"%s"}' "$k" "$(key_label "$k")" "$e" "$size"
        done
        printf '],"total_bytes":%d,"total_size":"%s"}\n' "$total" "$(human "$total")"
        exit 0
    fi
    echo -e "\n${WHITE}  DRY RUN — reclaimable space per category:${RESET}"
    printf "  ${GREY}%-40s %12s${RESET}\n" "Category" "Size"
    total=0
    for k in "${ALL_KEYS[@]}"; do
        case "$k" in
        aptcache | unused) printf "  %-40s %12s\n" "$(key_label "$k")" "n/a" ;;
        brokenlinks | emptydirs) printf "  %-40s %12s\n" "$(key_label "$k")" "counted" ;;
        *)
            e=$(estimate "$k")
            total=$((total + e))
            printf "  %-40s %12s\n" "$(key_label "$k")" "$(human "$e")"
            ;;
        esac
    done
    printf "  ${GREY}%-40s %12s${RESET}\n" "Estimated total" "$(human "$total")"
    echo -e "${GREY}  (unused-packages count unknown until autoremove runs)${RESET}\n"
    exit 0
fi

SELECTED=()
for e in "${EXCLUDE_KEYS[@]}"; do
    if ! key_allowlisted "$e"; then
        echo -e "${RED}Unknown --exclude key: $e${RESET}"
        exit 2
    fi
done
if [ "$RUN_ALL" -eq 1 ]; then
    for k in "${ALL_KEYS[@]}"; do
        skip=0
        for e in "${EXCLUDE_KEYS[@]}"; do
            if [ "$e" = "$k" ]; then
                skip=1
                break
            fi
        done
        [ "$skip" -eq 0 ] && SELECTED+=("$k")
    done
elif [ "${#TARGET_KEYS[@]}" -gt 0 ]; then
    for k in "${TARGET_KEYS[@]}"; do
        if ! key_allowlisted "$k"; then
            echo -e "${RED}Unknown category key: $k${RESET}"
            exit 2
        fi
        SELECTED+=("$k")
    done
else
    SELECTED=()
    while IFS=$'\t' read -r k _rest; do
        [ -n "$k" ] && SELECTED+=("$k")
    done < <(fzf_menu)
fi

if [ "${#SELECTED[@]}" -eq 0 ]; then
    exit 0
fi

RESOLVED_KEYS=()
for choice in "${SELECTED[@]}"; do
    k=$(resolve_key "$choice")
    if [ -z "$k" ]; then
        echo -e "${RED}Unknown selection: $choice${RESET}"
        exit 2
    fi
    RESOLVED_KEYS+=("$k")
done
SELECTED=("${RESOLVED_KEYS[@]}")

if [ "$ASSUME_YES" -ne 1 ]; then
    echo ""
    echo -e "${WHITE}  Selected for cleanup:${RESET}"
    total=0
    for k in "${SELECTED[@]}"; do
        case "$k" in
        aptcache | unused | brokenlinks | emptydirs) printf "  ${GREY}- %s${RESET}\n" "$(key_label "$k")" ;;
        *)
            e=$(estimate "$k")
            total=$((total + e))
            printf "  ${GREY}- %-30s %s${RESET}\n" "$(key_label "$k")" "$(human "$e")"
            ;;
        esac
    done
    printf "  ${GREY}Estimated total: %s${RESET}\n" "$(human "$total")"
    read -r -p $'\e[1;38;2;37;190;106m  Start cleanup? (y/n): \e[0m' confirm
    if [[ "$confirm" != "y" && "$confirm" != "Y" ]]; then
        echo -e "\n${DARK_GREEN}  Cancelled.${RESET}"
        exit 0
    fi
fi

if [ "$JSON_OUT" -ne 1 ]; then
    echo -e "\n${GREEN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
fi
for choice in "${SELECTED[@]}"; do
    run_key "$choice"
done
if [ "$JSON_OUT" -ne 1 ]; then
    echo -e "${GREEN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
fi

show_summary

if [ "$JSON_OUT" -eq 1 ]; then
    save_log >/dev/null 2>&1 || true
elif [ "$ASSUME_YES" -eq 1 ] || { [ "$RUN_ALL" -ne 1 ] && [ "${#TARGET_KEYS[@]}" -gt 0 ]; }; then
    if save_log; then
        echo -e "${GREY}  Report saved: $LOG_FILE${RESET}"
    fi
else
    echo ""
    read -r -p $'\e[1;38;2;37;190;106m  Save cleanup report? (y/n): \e[0m' save_report
    if [[ "$save_report" == "y" || "$save_report" == "Y" ]]; then
        if save_log; then
            echo -e "${GREEN}  Report saved: $LOG_FILE${RESET}"
        else
            echo -e "${RED}  Could not save cleanup report.${RESET}"
        fi
    else
        echo -e "${GREY}  No cleanup report saved.${RESET}"
    fi
fi
