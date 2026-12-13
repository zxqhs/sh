#!/bin/bash

#
# >>> UPDATE-N-CLEAR.SH <<<
#
# Обновление и удаление
# ненужных файлов системы.
#

set -uo pipefail

# ── Цвета ──────────────────────────────────────────────
RED=$'\033[0;31m'
GREEN=$'\033[0;32m'
YELLOW=$'\033[0;33m'
CYAN=$'\033[0;36m'
DIM=$'\033[2m'
BOLD=$'\033[1m'
RESET=$'\033[0m'

# ── Пункты меню ────────────────────────────────────────
MENU_ITEMS=(
    "Обновление системы (pacman + flatpak)"
    "Кэш pacman и пакеты-сироты"
    "Временные файлы и кэш программ"
    "Кэш браузера Zen"
    "Данные сайтов Firefox (storage/default)"
    "Данные сайтов Zen (storage/default)"
    "Журналы systemd (старше 7 дней)"
)
STATES=(0 0 0 0 0 0 0)
SELECTED=0
ALL_INDEX=${#MENU_ITEMS[@]}
ROW_COUNT=$((${#MENU_ITEMS[@]} + 1))

# ── Логотип ────────────────────────────────────────────
show_logo() {
    echo "                            _          _ "
    echo "  ___ ___  ___  ___ ___ _  (_)__  ____(_)"
    echo " (_─<╱ _ ╲╱ _ ╲╱ _ '╱  ' ╲╱ ╱ _ ╲╱ __╱ ╱ "
    echo "╱___╱╲___╱_╱╱_╱╲_,_╱_╱_╱_╱_╱╲___╱_╱ ╱_╱  "
    echo "                                         "
}

# ── Хелперы вывода ─────────────────────────────────────
info() { echo -e "${CYAN}[info]${RESET} $*"; }
ok() { echo -e "${GREEN}[ ok ]${RESET} $*"; }
skip() { echo -e "${DIM}[skip] $*${RESET}"; }
fail() { echo -e "${RED}[fail]${RESET} $*" >&2; }

log_section() {
    echo
    echo -e "${BOLD}${CYAN}▶ $*${RESET}"
    echo -e "${DIM}────────────────────────────────────────────${RESET}"
}

pause() {
    echo
    read -rsn1 -p "${DIM}Нажмите любую клавишу...${RESET}" || true
}

free_kb() { df -Pk -- "$HOME" | awk 'NR==2 {print $4}'; }

# ══════════════════════════════════════════════════════
#  ЗАДАЧИ
# ══════════════════════════════════════════════════════

# ── 1. Обновление системы ──────────────────────────────
task_update() {
    log_section "Обновление системы"

    local required_kb=$((12 * 1024 * 1024))
    local available_kb available_gib

    available_kb=$(free_kb)
    if [[ ! "$available_kb" =~ ^[0-9]+$ ]]; then
        fail "Не удалось определить объём свободного места"
        return 1
    fi

    available_gib=$(awk -v kb="$available_kb" 'BEGIN {printf "%.2f", kb / 1024 / 1024}')
    info "Свободно: $available_gib ГиБ (требуется ≥ 12 ГиБ)"

    if ((available_kb < required_kb)); then
        fail "Недостаточно места — обновление отменено"
        return 1
    fi

    echo
    info "sudo pacman -Syu"
    sudo pacman -Syu

    if command -v flatpak &>/dev/null; then
        echo
        info "flatpak update"
        flatpak update
    else
        skip "flatpak не установлен"
    fi
}

# ── 2. Кэш pacman и сироты ─────────────────────────────
task_pacman_cache() {
    log_section "Кэш pacman и пакеты-сироты"

    info "pacman -Scc (ответьте [y], затем Enter)"
    sudo pacman -Scc
    echo

    info "Удаление /var/cache/pacman/pkg/*"
    sudo rm -rf /var/cache/pacman/pkg/*
    echo

    local orphans
    if orphans=$(pacman -Qtdq 2>/dev/null) && [[ -n "$orphans" ]]; then
        info "Найдены пакеты-сироты:"
        echo "$orphans"
        echo "$orphans" | sudo pacman -Rns -
    else
        skip "Пакетов-сирот не найдено"
    fi
}

# ── Удаление пути/маски с проверками ───────────────────
clean_path() {
    local IFS=
    local -a matches
    shopt -s nullglob dotglob
    matches=($1) # пустой IFS: пробелы в пути не режут слова, глоб работает
    shopt -u nullglob dotglob

    # путь без * nullglob не отфильтровывает, поэтому проверяем существование
    ((${#matches[@]})) && [[ -e ${matches[0]} || -L ${matches[0]} ]] || return 0
    rm -rf -- "${matches[@]}" &&
        ok "$1 (${#matches[@]} шт.)" ||
        fail "$1"
}

# ── 3. Временные файлы и кэш программ ──────────────────

task_temp_cache() {
    log_section "Временные файлы и кэш программ"

    local w64="$HOME/.wine64/drive_c"
    local w32="$HOME/.wine/drive_c"
    local osu="$HOME/.local/share/wineprefixes/osu-wineprefix/drive_c"
    local steam="$HOME/.local/share/Steam"

    local -a targets=(
        "$HOME/.cache/*"
        "$w64/users/$USER/AppData/Local/Temp/*"
        "$w64/users/$USER/AppData/Roaming/.minecraft/assets/skins/*"
        "$w64/users/$USER/AppData/Roaming/.minecraft/screenshots/*"
        "$w64/windows/temp/*"
        "$w32/users/$USER/AppData/Local/Microsoft/Windows/INetCache/*"
        "$w32/users/$USER/AppData/Local/Overwolf/Temp/*"
        "$w32/windows/Microsoft.NET/Framework64/v4.0.30319/SetupCache/*"
        "$w32/windows/temp"
        "$osu/windows/Microsoft.NET/Framework64/v4.0.30319/SetupCache/*"
        "$HOME/.tlauncher/cache/*"
        "$HOME/.tlauncher/logs/*"
        "$HOME/.var/app/*/cache/*"
        "$HOME/.cargo/registry/*"
        "$HOME/.cargo/git/*"
        "$HOME/.npm/_cacache/*"
        "$HOME/.npm/_logs/*"
        "$HOME/.npm/_npx/*"
        "$HOME/.bun/install/cache/*"
        "$HOME/.gradle/caches/*"
        "$HOME/.gradle/wrapper/dists/*"
        "$HOME/.gradle/daemon/*"
        "$steam/steamapps/shadercache/*"
        "$steam/appcache/httpcache/*"
        "$steam/config/htmlcache/*"
        "$HOME/.opencode-mem/data/.cache/*"
        "$HOME/.local/share/TelegramDesktop/tdata/emoji/*"
        "$HOME/.local/share/TelegramDesktop/log"
        "$HOME/.local/share/TelegramDesktop/tdata/user_data/*"
        "$HOME/.local/share/AyuGramDesktop/tdata/audio_cache/*"
        "$HOME/.local/share/AyuGramDesktop/tdata/user_data/*"
        "$HOME/.local/share/AyuGramDesktop/tdata/emoji/*"
        "$HOME/.local/share/AyuGramDesktop/log"
        "$HOME/.local/share/Trash/files/*"
        "$HOME/.local/share/vicinae/clipboard-data/*"
    )

    local app dir
    for app in discord obsidian Electron Prizrak-Box; do
        for dir in Cache "Code Cache" GPUCache DawnGraphiteCache DawnWebGPUCache; do
            targets+=("$HOME/.config/$app/$dir/*")
        done
    done

    local t
    for t in "${targets[@]}"; do
        clean_path "$t"
    done

    # файлы модулей Go доступны только на чтение, поэтому не через clean_path
    if command -v go &>/dev/null; then
        go clean -modcache && ok "go clean -modcache" || fail "go clean -modcache"
    fi
}

# ── 4. Кэш браузера Zen ────────────────────────────────
task_zen_cache() {
    log_section "Кэш браузера Zen"

    local base_path="$HOME/.config/zen"
    if [[ ! -d "$base_path" ]]; then
        fail "Путь не найден: $base_path"
        return 1
    fi

    local found=false cache_dir
    while IFS= read -r -d '' cache_dir; do
        found=true
        clean_path "$cache_dir/*"
    done < <(find "$base_path" -type d -name "cache" -prune -print0 2>/dev/null)

    $found || skip "Папки 'cache' не найдены"
}

# ── Данные сайтов (storage/default) в профилях Firefox/Zen ──
# Имя профиля (<случайные 8 символов>.<название>) нестабильно и может
# содержать пробелы и скобки, поэтому профили ищутся перебором: подходит
# любой каталог внутри base_path, где есть storage/default.
# Внимание: storage/default — это IndexedDB, localStorage, Service Workers
# и Cache API сайтов, а не HTTP-кэш. Возможен разлогин на сайтах.

# Печатает PID браузера, который держит профиль $1 (по lock-симлинку).
# Код возврата ≠ 0, если профиль не занят или lock устарел.
# Занятость определяется по профилю, а не по имени процесса: у Zen и Firefox
# процессы называются похоже, и по имени их легко перепутать.
browser_profile_pid() {
    local target pid comm
    target=$(readlink -- "$1/lock" 2>/dev/null) || return 1
    pid=${target##*+}
    [[ $pid =~ ^[0-9]+$ ]] || return 1
    kill -0 "$pid" 2>/dev/null || return 1
    { read -r comm <"/proc/$pid/comm"; } 2>/dev/null || return 1
    # защита от устаревшего lock, PID которого занял чужой процесс
    [[ $comm == firefox* || $comm == zen* ]] || return 1
    echo "$pid"
}

# clean_browser_storage <название> <каталог с профилями>
# Если браузер открыт — спрашивает разрешение закрыть, после очистки
# запускает его снова (той же командой, которой он был запущен).
clean_browser_storage() {
    local name="$1" base_path="$2"

    log_section "Данные сайтов $name (storage/default)"

    if [[ ! -d "$base_path" ]]; then
        fail "Путь не найден: $base_path"
        return 1
    fi

    local -a profiles=()
    local profile pid
    while IFS= read -r -d '' profile; do
        if [[ -d "$profile/storage/default" ]]; then
            profiles+=("$profile")
        fi
    done < <(find "$base_path" -mindepth 1 -maxdepth 1 -type d -print0 2>/dev/null)

    if ((${#profiles[@]} == 0)); then
        skip "Профили со storage/default не найдены"
        return 0
    fi

    # Какие профили сейчас заняты запущенным браузером
    local -a pids=() cmds=()
    local cmd
    for profile in "${profiles[@]}"; do
        if pid=$(browser_profile_pid "$profile"); then
            pids+=("$pid")
            cmd=""
            { IFS= read -r -d '' cmd <"/proc/$pid/cmdline"; } 2>/dev/null || true
            [[ -n $cmd ]] && cmds+=("$cmd")
        fi
    done

    local reopen=false
    if ((${#pids[@]})); then
        local answer
        read -rp "$name запущен. Закрыть его для очистки? [y/N] " answer
        if [[ ! "$answer" =~ ^[YyДд]$ ]]; then
            skip "Очистка $name отменена — браузер остался открытым"
            return 0
        fi

        info "Закрываю $name..."
        kill "${pids[@]}" 2>/dev/null

        local n p alive=false
        for ((n = 0; n < 100; n++)); do
            alive=false
            for p in "${pids[@]}"; do
                kill -0 "$p" 2>/dev/null && alive=true
            done
            $alive || break
            sleep 0.2
        done

        if $alive; then
            fail "$name не закрылся за 20 секунд — очистка отменена"
            return 1
        fi
        reopen=true
    fi

    for profile in "${profiles[@]}"; do
        info "Профиль: ${profile##*/}"
        clean_path "$profile/storage/default/*"
    done

    if $reopen; then
        if ((${#cmds[@]})); then
            info "Запускаю $name снова"
            for cmd in "${cmds[@]}"; do
                setsid nohup "$cmd" &>/dev/null &
            done
        else
            skip "Не удалось определить команду запуска — откройте $name вручную"
        fi
    fi
}

# ── 5. Данные сайтов Firefox ───────────────────────────
task_firefox_storage() {
    clean_browser_storage "Firefox" "$HOME/.mozilla/firefox"
}

# ── 6. Данные сайтов Zen ───────────────────────────────
task_zen_storage() {
    clean_browser_storage "Zen" "$HOME/.config/zen"
}

# ── 7. Журналы systemd ─────────────────────────────────
task_journal() {
    log_section "Журналы systemd"
    sudo journalctl --vacuum-time=7d &&
        ok "Оставлены записи за последние 7 дней" ||
        fail "journalctl --vacuum-time=7d"
}

# ── Диспетчер ──────────────────────────────────────────
run_task() {
    case "$1" in
    0) task_update ;;
    1) task_pacman_cache ;;
    2) task_temp_cache ;;
    3) task_zen_cache ;;
    4) task_firefox_storage ;;
    5) task_zen_storage ;;
    6) task_journal ;;
    esac
}

# ══════════════════════════════════════════════════════
#  TUI-МЕНЮ
# ══════════════════════════════════════════════════════

count_selected() {
    local s n=0
    for s in "${STATES[@]}"; do
        ((n += s))
    done
    echo "$n"
}

all_on() {
    local i
    for i in "${!STATES[@]}"; do
        ((STATES[i] == 0)) && return 1
    done
    return 0
}

reset_states() {
    local i
    for i in "${!STATES[@]}"; do
        STATES[i]=0
    done
}

toggle_all() {
    local new=1
    all_on && new=0
    local i
    for i in "${!STATES[@]}"; do
        STATES[i]=$new
    done
}

draw_menu() {
    clear
    show_logo

    local i count
    count=$(count_selected)

    echo -e "${BOLD}Меню${RESET} ${DIM}(выбрано: $count/${#MENU_ITEMS[@]})${RESET}"
    echo -e "${DIM}↑/↓ или j/k — навигация · Space — выбрать · A — всё · Enter — запуск · Q — выход${RESET}"
    echo

    for i in "${!MENU_ITEMS[@]}"; do
        local box="[ ]"
        ((STATES[i])) && box="[${GREEN}✔${RESET}]"

        if ((i == SELECTED)); then
            echo -e " ${CYAN}❯${RESET} ${box} ${BOLD}${MENU_ITEMS[i]}${RESET}"
        else
            echo -e "   ${box} ${MENU_ITEMS[i]}"
        fi
    done

    echo -e "   ${DIM}─────────────────────────────────${RESET}"

    local all_box="[ ]"
    all_on && all_box="[${GREEN}✔${RESET}]"

    if ((SELECTED == ALL_INDEX)); then
        echo -e " ${CYAN}❯${RESET} ${all_box} ${BOLD}Всё сразу${RESET}"
    else
        echo -e "   ${all_box} Всё сразу"
    fi
    echo
}

read_key() {
    local seq
    IFS= read -rsn1 key 2>/dev/null || true
    if [[ "$key" == $'\x1b' ]]; then
        IFS= read -rsn2 -t 0.05 seq 2>/dev/null || true
        key+="$seq"
    fi
}

run_selected() {
    local i

    tput cnorm 2>/dev/null || true
    clear
    show_logo

    if (($(count_selected) == 0)); then
        echo -e "${YELLOW}Ничего не выбрано.${RESET} Отметьте задачи пробелом."
    else
        local before after freed
        before=$(free_kb)

        for i in "${!MENU_ITEMS[@]}"; do
            if ((STATES[i])); then
                run_task "$i"
                echo
            fi
        done

        after=$(free_kb)
        if [[ "$before" =~ ^[0-9]+$ && "$after" =~ ^[0-9]+$ ]]; then
            freed=$(awk -v a="$after" -v b="$before" 'BEGIN {printf "%.1f", (a - b) / 1024}')
        fi

        echo -e "${GREEN}${BOLD}══════════════════════════════════════${RESET}"
        echo -e "${GREEN}${BOLD} Готово!${RESET} Освобождено: ${BOLD}${freed:-?} МиБ${RESET}"
        echo -e "${DIM} Рекомендуется перезагрузка.${RESET}"
        echo -e "${GREEN}${BOLD}══════════════════════════════════════${RESET}"

        reset_states
    fi

    pause
    tput civis 2>/dev/null || true
}

menu() {
    tput civis 2>/dev/null || true

    while true; do
        draw_menu

        local key
        read_key

        case "$key" in
        $'\x1b[A' | k) ((SELECTED = (SELECTED - 1 + ROW_COUNT) % ROW_COUNT)) ;;
        $'\x1b[B' | j) ((SELECTED = (SELECTED + 1) % ROW_COUNT)) ;;
        ' ')
            if ((SELECTED == ALL_INDEX)); then
                toggle_all
            else
                ((STATES[SELECTED] ^= 1))
            fi
            ;;
        a | A | ф | Ф) toggle_all ;;
        q | Q | й | Й | $'\x1b') return ;;
        "") run_selected ;;
        esac
    done
}

main() {
    trap 'tput cnorm 2>/dev/null' EXIT
    menu
    clear
    echo "See you next time.."
}

main
