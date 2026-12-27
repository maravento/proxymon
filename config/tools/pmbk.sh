#!/bin/bash
# maravento.com
#
################################################################################
#
# pmbk -- configuration backup for proxymon
# FILE: tools/pmbk.sh
#
# USAGE:
# COMMAND                        ACTION
# sudo bash pmbk.sh              Create a backup now
# sudo bash pmbk.sh --install    Register the @monthly cron entry
# sudo bash pmbk.sh --uninstall  Remove the cron entry (keeps archives)
# sudo bash pmbk.sh --restore    Restore a backup chosen from the list
#
# LOG: /var/log/proxymon.log
#
################################################################################

set -euo pipefail

# root check
if [ "$(command -p id -u)" != "0" ]; then
    echo "$(command -p date '+%Y-%m-%d %H:%M:%S') ERROR: This script must be run as root -abort" >&2
    exit 1
fi

# ------------------------------------------------------------------------------
# REQUIREMENTS
# ------------------------------------------------------------------------------

# path for cron
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

# logging
log_file="/var/log/proxymon.log"
log() {
    local log_msg="$(date '+%Y-%m-%d %H:%M:%S') $1"
    echo "$log_msg" >> "$log_file" 2>/dev/null || true
    if [[ "$1" == ERROR:* ]]; then
        echo "$log_msg" >&2
    else
        echo "$log_msg"
    fi
}

# prevent overlapping runs
script_lock="/var/lock/$(basename "$0" .sh).lock"
(umask 077; : >> "$script_lock") || {
    echo "$(date '+%Y-%m-%d %H:%M:%S') ERROR: cannot open $(basename "$script_lock") -abort" >&2
    exit 1
}
exec 200>"$script_lock"
if ! flock -n 200; then
    log "ERROR: script $(basename "$0") is already running -abort"
    exit 1
fi

# dependencies
for dep_pkg in zip unzip iproute2 coreutils findutils util-linux cron diffutils grep; do
    if [[ "$(dpkg-query -W -f='${Status}' "$dep_pkg" 2>/dev/null)" != *"ok installed"* ]]; then
        log "ERROR: dependency '$dep_pkg' is not installed -abort"
        exit 1
    fi
done

# ------------------------------------------------------------------------------
# VARIABLES
# ------------------------------------------------------------------------------

# validation - integer only; use directly with =~
UH_UINT='^(0|[1-9][0-9]*)$'

proxymon_env="/etc/proxymon/proxymon.env"
restore_tmp=""

# ------------------------------------------------------------------------------
# FUNCTIONS
# ------------------------------------------------------------------------------

# CRON_D
# Replace one task; retain other project tasks and serialize writers.
cron_d_set() (
    local match="$1" line="$2"
    local cron_file="/etc/cron.d/proxymon"
    local cron_tmp cron_status

    [ -n "$match" ] || return 1
    [ ! -L "$cron_file" ] || return 1
    [ ! -e "$cron_file" ] || [ -f "$cron_file" ] || return 1
    [ ! -L "${cron_file}.lock" ] || return 1
    (umask 077; : >> "${cron_file}.lock") || return 1
    exec 201>"${cron_file}.lock" || return 1
    flock -x 201 || return 1
    if [ -e "${cron_file}.update-disabled" ] && [ "${UPDATE_CRON_OWNER:-}" != "$$" ]; then
        return 1
    fi

    cron_tmp=$(mktemp "${cron_file}.XXXXXX") || return 1
    trap 'rm -f -- "$cron_tmp"' EXIT
    if [ -f "$cron_file" ]; then
        grep -vF -- "$match" "$cron_file" > "$cron_tmp" || {
            cron_status=$?
            [ "$cron_status" -eq 1 ] || return 1
        }
    fi
    if [ -n "$line" ]; then
        printf '%s\n' "$line" >> "$cron_tmp" || return 1
    fi
    if [ -s "$cron_tmp" ]; then
        chmod 644 "$cron_tmp" && chown root:root "$cron_tmp" || return 1
        mv -fT -- "$cron_tmp" "$cron_file" || return 1
    else
        rm -f -- "$cron_file" || return 1
    fi
)

# Monthly is the floor, not a recommendation: it exists so an untouched
# system still has a recent copy. Run it by hand before any change.
register_cron() {
    # Deploy self first: the cron entry must point at a path that exists,
    # whether this ran from the repo or from its final location.
    local script_path
    script_path="$(readlink -f "$0")"
    if [ "$script_path" != "$installed_path" ]; then
        if ! mkdir -p "$(dirname "$installed_path")"; then
            log "ERROR: cannot create $(dirname "$installed_path") -abort"
            exit 1
        fi
        install -m 644 -o root -g root "$(dirname "$script_path")/proxymonenv.sh" "$(dirname "$installed_path")/proxymonenv.sh" \
            || { log "ERROR: cannot deploy proxymonenv.sh -abort"; exit 1; }
        cmp -s -- "$(dirname "$script_path")/proxymonenv.sh" "$(dirname "$installed_path")/proxymonenv.sh" \
            || { log "ERROR: src and dst do not match: proxymonenv.sh -abort"; exit 1; }
        install -m 750 -o root -g root "$script_path" "$installed_path" \
            || { log "ERROR: cannot deploy $(basename "$installed_path") -abort"; exit 1; }
        cmp -s -- "$script_path" "$installed_path" \
            || { log "ERROR: src and dst do not match: $(basename "$installed_path") -abort"; exit 1; }
        log "INFO: deployed to $installed_path"
    fi

    cron_d_set "$installed_path" "@monthly root $installed_path" || { log "ERROR: cannot write project cron -abort"; return 1; }
    log "INFO: pmbk backup cron registered, runs @monthly"
}

deregister_cron() {
    cron_d_set "$installed_path" "" || { log "ERROR: cannot write project cron -abort"; return 1; }
    log "INFO: pmbk backup cron removed, archives kept"
}

# Keep only the last 3 backups. --restore calls it at the end, so a failed
# restore never loses the chosen backup.
prune_backups() {
    if [[ "$(readlink -m -- "$backup_dir")" != "$backup_dir" ]]; then
        log "ERROR: BACKUP_DIR must be $backup_dir -abort"
        exit 1
    fi
    local backup_pattern retention_ok
    backup_pattern=".*/pmbk_[0-9]{8}_[0-9]{6}[.]zip"
    retention_ok=1
    find "$backup_dir" -mindepth 1 -maxdepth 1 -regextype posix-extended \
        \( ! -type f -o ! -regex "$backup_pattern" \) -exec rm -rf -- {} + || retention_ok=0
    find "$backup_dir" -mindepth 1 -maxdepth 1 -regextype posix-extended \
        -type f -regex "$backup_pattern" -print0 |
        sort -z | head -z -n -3 | xargs -0 -r rm -f -- || retention_ok=0
    (( retention_ok )) || log "WARNING: backup retention incomplete -alert"
}

do_backup() {
    if ! install -d -m 700 -o root -g root "$backup_dir"; then
        log "ERROR: cannot create BACKUP_DIR from $(basename "$proxymon_env") -abort"
        exit 1
    fi

    local php_version="" backup_item backup_part backup_zip progress_pid
    local zip_output zip_status
    local -a backup_list
    if command -v php >/dev/null 2>&1; then
        # First line of php -v: "PHP 8.3.6 (cli) ..."; keep major.minor
        php_version=$(php -v 2>/dev/null || true)
        php_version="${php_version%%$'\n'*}"
        php_version="${php_version#PHP }"
        php_version="${php_version%%-*}"
        php_version=$(cut -d. -f1-2 <<< "${php_version%% *}")
    fi

    # Project files and relevant system configuration are listed explicitly
    # so the project state can be restored.
    backup_list=()
    for backup_item in \
        /etc/proxymon/proxymon.env \
        "$WEB_ROOT" \
        "$CONFIG_DIR" \
        "$REPORT_PATH" \
        "$REPORT_STATS_PATH" \
        "$SQUIDMON_CONFIG" \
        "$TOOL_REPORT_DIR" \
        "$LLM_ENV_FILE" \
        "$ACL_PATH"/mac-*.txt \
        "$ACL_SQUID_PATH" \
        "$ACL_BANDATA_PATH" \
        "$ALLOW_LIST" \
        "$BLOCK_LIST_DAY" \
        "$BLOCK_LIST_WEEK" \
        "$BLOCK_LIST_MONTH" \
        /etc/apache2/sites-available/proxymon.conf \
        /etc/apache2/sites-available/warning.conf \
        /etc/apache2/ports.conf \
        /etc/apache2/apache2.conf \
        /etc/apache2/conf-available/security.conf \
        /etc/apache2/mods-available/mpm_prefork.conf \
        /etc/logrotate.d/bandata \
        /etc/logrotate.d/proxymon \
        /etc/cron.d/proxymon \
        ${php_version:+"/etc/php/$php_version/apache2/php.ini"}
    do
        if [ -e "$backup_item" ]; then
            backup_list+=("$backup_item")
        else
            log "INFO: $backup_item not found"
        fi
    done

    if (( ${#backup_list[@]} == 0 )); then
        log "ERROR: cannot find Proxymon installation paths -abort"
        exit 1
    fi

    # Build under a .part name so zip always starts from nothing, and so a failed
    # run can only ever delete its own work. The archive takes its final name once
    # zip has succeeded, which also keeps the retention glob from seeing a partial.
    backup_zip="${backup_dir}/pmbk_$(date +%Y%m%d_%H%M%S).zip"
    while [[ -e "$backup_zip" || -L "$backup_zip" \
          || -e "${backup_zip}.part" || -L "${backup_zip}.part" ]]; do
        sleep 1
        backup_zip="${backup_dir}/pmbk_$(date +%Y%m%d_%H%M%S).zip"
    done
    backup_part="${backup_zip}.part"
    trap 'rm -f -- "$backup_part"; log "ERROR: backup interrupted -abort"; exit 130' INT
    if (
        umask 077
        if [[ -t 2 ]] && zip_output=$(mktemp); then
            printf 'Compressing' >&2
            # fd 200 is closed here so the orphan sleep cannot keep the lock after the script exits
            while sleep 1; do printf '.' >&2; done 200>&- &
            progress_pid=$!
            trap '
                kill "$progress_pid" 2>/dev/null || true
                wait "$progress_pid" 2>/dev/null || true
                printf "\n" >&2
                cat -- "$zip_output" >&2
                rm -f -- "$zip_output"
            ' EXIT
            zip -MM -r -q -y "$backup_part" "${backup_list[@]}" >"$zip_output" 2>&1
        else
            zip -MM -r -q -y "$backup_part" "${backup_list[@]}"
        fi
    ); then
        trap - INT
        chmod 600 "$backup_part"
        if ! mv -fT -- "$backup_part" "$backup_zip"; then
            rm -f "$backup_part"
            log "ERROR: cannot rename to $(basename "$backup_zip") -abort"
            exit 1
        fi
        log "INFO: backup written to $(basename "$backup_zip")"
    else
        zip_status=$?
        trap - INT
        rm -f "$backup_part"
        log "ERROR: zip failed ($zip_status): $(basename "$backup_zip") -abort"
        exit 1
    fi
}

# KEY CHECK
# Add to key_errors every path key that is missing or invalid in the file
check_env_keys() {
    local env_key
    for env_key in CONFIG_DIR WEB_ROOT REPORT_PATH REPORT_STATS_PATH SQUIDMON_CONFIG TOOL_REPORT_DIR LLM_ENV_FILE ACL_PATH ACL_SQUID_PATH ACL_BANDATA_PATH ALLOW_LIST BLOCK_LIST_DAY BLOCK_LIST_WEEK BLOCK_LIST_MONTH; do
        if ! grep -q "^${env_key}=" "$1" 2>/dev/null; then
            key_errors+=("$env_key missing line")
        elif [[ -z "${!env_key:-}" ]]; then
            key_errors+=("$env_key not set")
        elif [[ " CONFIG_DIR WEB_ROOT REPORT_PATH REPORT_STATS_PATH SQUIDMON_CONFIG TOOL_REPORT_DIR LLM_ENV_FILE ACL_PATH ACL_SQUID_PATH ACL_BANDATA_PATH ALLOW_LIST BLOCK_LIST_DAY BLOCK_LIST_WEEK BLOCK_LIST_MONTH " == *" $env_key "* ]] \
             && [[ "${!env_key}" != /* || "${!env_key}" == / ]]; then
            key_errors+=("$env_key invalid absolute path")
        fi
    done
}

# Remove from the extracted copy what must not be restored. A linked folder is
# left alone: its content belongs to the server, not to the copy
drop_staged() {
    local parent
    parent="$(dirname "${stage}$1")"
    [ "$(readlink -m -- "$parent")" = "$parent" ] || return 0
    rm -rf -- "${stage}$1"
}

# Keep what exists now: reports, the lists that bandata generates, and the MAC
# and Squid lists that other projects maintain. Only missing ones are restored
drop_current() {
    local entry restore_item
    while IFS= read -r -d '' entry; do
        restore_item="${entry#"$stage"}"
        case "$restore_item" in
            "$ACL_SQUID_PATH"/blockpatterns.txt|"$ACL_SQUID_PATH"/blockdomains.txt|"$ACL_SQUID_PATH"/blocktlds.txt) continue ;;
        esac
        if [ -e "$restore_item" ] || [ -L "$restore_item" ]; then drop_staged "$restore_item"; fi
    done < <(
        for restore_item in "$REPORT_PATH" "$REPORT_STATS_PATH" "$TOOL_REPORT_DIR" "$ACL_SQUID_PATH"; do
            [ ! -d "${stage}${restore_item}" ] || find "${stage}${restore_item}" -mindepth 1 -maxdepth 1 -print0
        done
        for entry in "$BLOCK_LIST_DAY" "$BLOCK_LIST_WEEK" "$BLOCK_LIST_MONTH"; do printf '%s\0' "${stage}${entry}"; done
        for entry in "${stage}${ACL_PATH}"/mac-*.txt; do printf '%s\0' "$entry"; done
    )
}

# keep_port <apache site> <env file> <env key>
# ports.conf is not restored: use the current port that Apache listens on
keep_port() {
    local site="$1" env_file="$2" env_key="$3" port
    for port in \
        "$(sed -nE 's/^[[:space:]]*<VirtualHost[[:space:]]+[^>]*:([0-9]+)>.*/\1/p' "$site" 2>/dev/null | head -n 1)" \
        "$(sed -n "s/^${env_key}=//p" "$env_file" 2>/dev/null | head -n 1)"; do
        [[ "$port" =~ $UH_UINT ]] || continue
        grep -qE "^[[:space:]]*Listen[[:space:]]+([^[:space:]]+:)?${port}([[:space:]]|$)" \
            /etc/apache2/ports.conf 2>/dev/null || continue
        if [ -f "${stage}${site}" ]; then
            sed -i -E "0,/^[[:space:]]*<VirtualHost/s/^([[:space:]]*<VirtualHost[[:space:]]+[^>]*:)[0-9]+>/\1${port}>/" \
                "${stage}${site}" || return 1
        fi
        sed -i "s/^${env_key}=.*/${env_key}=${port}/" "${stage}${env_file}" || return 1
        printf -v "$env_key" '%s' "$port"
        return 0
    done
    return 0
}

# Restore one backup chosen from the list. A new backup is made first.
do_restore() {
    local copies=() entries=() copy_name stamp choice confirm entry copy_index stage
    local allowed_path allowed_paths=() restore_item port
    local key_errors=()

    if [[ ! -t 0 ]]; then
        log "ERROR: restore needs an interactive terminal -abort"
        exit 1
    fi
    # The installer lock: an update in progress also pauses the cron
    (umask 077; : >> /var/lock/pmsetup.lock)
    exec 204>>/var/lock/pmsetup.lock
    if ! flock -n 204; then
        log "ERROR: pmsetup.sh is running; try again later -abort"
        exit 1
    fi
    mapfile -t copies < <(find "$backup_dir" -mindepth 1 -maxdepth 1 -type f -regextype posix-extended \
        -regex '.*/pmbk_[0-9]{8}_[0-9]{6}[.]zip' 2>/dev/null | sort -r)
    if (( ${#copies[@]} == 0 )); then
        log "ERROR: no backups found in $backup_dir -abort"
        exit 1
    fi

    echo ""
    echo "==== Proxymon Restore ===="
    for copy_index in "${!copies[@]}"; do
        copy_name="$(basename "${copies[$copy_index]}")"
        echo "$((copy_index + 1))) ${copy_name:5:4}-${copy_name:9:2}-${copy_name:11:2} ${copy_name:14:2}:${copy_name:16:2}:${copy_name:18:2}"
    done
    while true; do
        read -r -p "Select backup [Enter cancels]: " choice || {
            log "ERROR: cannot read backup selection -abort"
            exit 1
        }
        if [ -z "$choice" ]; then
            log "INFO: restore cancelled"
            return 0
        fi
        if [[ "$choice" =~ $UH_UINT ]] && (( ${#choice} <= 3 )) && (( choice >= 1 && choice <= ${#copies[@]} )); then
            break
        fi
        log "INFO: invalid backup selection -retry"
    done
    copy_name="$(basename "${copies[choice - 1]}")"
    stamp="${copy_name:5:4}-${copy_name:9:2}-${copy_name:11:2} ${copy_name:14:2}:${copy_name:16:2}:${copy_name:18:2}"

    # Work on a copy: the new backup can remove the oldest one by retention
    restore_tmp="$(mktemp -d /var/tmp/pmbk-restore.XXXXXX)" || {
        log "ERROR: cannot create the restore folder -abort"
        exit 1
    }
    trap 'rm -rf -- "$restore_tmp"' EXIT
    stage="${restore_tmp}/stage"
    if ! cp -- "${copies[choice - 1]}" "${restore_tmp}/copy.zip"; then
        log "ERROR: cannot copy $copy_name -abort"
        exit 1
    fi
    if ! unzip -tq "${restore_tmp}/copy.zip" >/dev/null 2>&1; then
        log "ERROR: backup $copy_name is damaged -abort"
        exit 1
    fi
    # The paths are those of the backup
    (umask 077; unzip -p "${restore_tmp}/copy.zip" "${proxymon_env#/}" > "${restore_tmp}/proxymon.env" 2>/dev/null) || true
    unset LAN SERVER_IP PANEL_PORT WARNING_PORT BACKUP_DIR
    key_errors=()
    load_proxymon_env "${restore_tmp}/proxymon.env" || key_errors+=("unreadable")
    check_env_keys "${restore_tmp}/proxymon.env"
    # With another BACKUP_DIR the next backups and updates would abort
    [ "${BACKUP_DIR:-}" = "$backup_dir" ] || key_errors+=("BACKUP_DIR")
    if (( ${#key_errors[@]} > 0 )); then
        log "ERROR: [1/2] invalid proxymon.env in the backup"
        log "ERROR: [2/2] the restore was not started -abort"
        exit 1
    fi
    if [ ! -f "$CONFIG_DIR/tools/proxymonenv.sh" ] || [ ! -d "$WEB_ROOT" ]; then
        log "ERROR: [1/2] proxymon is not installed in the backup folders"
        log "ERROR: [2/2] the restore was not started -abort"
        exit 1
    fi
    # Entries a backup may hold; anything else stops the restore
    allowed_paths=("$proxymon_env" "$WEB_ROOT" "$CONFIG_DIR" "$REPORT_PATH" "$REPORT_STATS_PATH"
        "$SQUIDMON_CONFIG" "$TOOL_REPORT_DIR" "$LLM_ENV_FILE" "$ACL_SQUID_PATH" "$ACL_BANDATA_PATH"
        "$ALLOW_LIST" "$BLOCK_LIST_DAY" "$BLOCK_LIST_WEEK" "$BLOCK_LIST_MONTH"
        /etc/apache2/sites-available/{proxymon,warning}.conf /etc/apache2/{ports,apache2}.conf
        /etc/apache2/conf-available/security.conf /etc/apache2/mods-available/mpm_prefork.conf
        /etc/logrotate.d/{bandata,proxymon} /etc/cron.d/proxymon)
    mapfile -t entries < <(unzip -Z1 "${restore_tmp}/copy.zip")
    for entry in "${entries[@]}"; do
        if ! [[ "$entry" =~ (^|/)\.\.(/|$) ]]; then
            for allowed_path in "${allowed_paths[@]}"; do
                [[ "/$entry" != "$allowed_path" && "/$entry" != "$allowed_path"/* ]] || continue 2
            done
            [[ "/$entry" != "$ACL_PATH"/mac-*.txt ]] || continue
            [[ ! "$entry" =~ ^etc/php/[0-9.]+/apache2/php\.ini$ ]] || continue
        fi
        log "ERROR: [1/2] unexpected entry in backup: $entry"
        log "ERROR: [2/2] the restore was not started -abort"
        exit 1
    done
    if ! (umask 022; unzip -X -K -q "${restore_tmp}/copy.zip" -d "$stage"); then
        log "ERROR: cannot extract $copy_name -abort"
        exit 1
    fi
    if ! ip -4 -o addr show dev "${LAN:-}" 2>/dev/null | grep -qF " ${SERVER_IP:-}/"; then
        log "ERROR: [1/2] the backup uses another LAN IP or interface"
        log "ERROR: [2/2] the restore was not started -abort"
        exit 1
    fi
    drop_current
    drop_staged "$CONFIG_DIR/tools/$(basename "$0")"
    if ! keep_port /etc/apache2/sites-available/proxymon.conf "$proxymon_env" PANEL_PORT \
        || ! keep_port /etc/apache2/sites-available/warning.conf "$proxymon_env" WARNING_PORT; then
        log "ERROR: [1/2] cannot keep the current port"
        log "ERROR: [2/2] the restore was not started -abort"
        exit 1
    fi

    # cp cannot replace a link with a folder, or a folder with a link
    for entry in "${entries[@]}"; do
        restore_item="/${entry%/}"
        if { [ -L "$restore_item" ] && [ -d "${stage}${restore_item}" ] && [ ! -L "${stage}${restore_item}" ]; } \
           || { [ -L "${stage}${restore_item}" ] && [ -d "$restore_item" ] && [ ! -L "$restore_item" ]; }; then
            log "ERROR: [1/2] link and folder differ: $(basename "$restore_item")"
            log "ERROR: [2/2] the restore was not started -abort"
            exit 1
        fi
    done

    echo ""
    echo "This replaces the Proxymon configuration and code, its web panel and the"
    echo "Squid block lists with the backup of $stamp."
    echo "Quotas, the allowed list and the AI key return to those of that date."
    echo "Current reports are kept; missing ones are recovered from the backup."
    echo "squid.conf, PHP and the general Apache settings are not changed."
    echo "A new backup is made first."
    read -r -p "Type RESTORE to continue: " confirm || {
        log "ERROR: cannot read confirmation -abort"
        exit 1
    }
    if [ "$confirm" != "RESTORE" ]; then
        log "INFO: restore cancelled"
        return 0
    fi

    # The new backup uses the paths of today, unless that file is damaged
    (
        if (( env_valid )); then load_proxymon_env "$proxymon_env" || exit 1; fi
        do_backup
    ) || exit 1

    # The same lock that bandata.sh uses
    (umask 077; : >> /var/lock/bandata.lock)
    exec 202>>/var/lock/bandata.lock
    if ! flock -w 60 202; then
        log "ERROR: bandata.sh is running; try again later -abort"
        exit 1
    fi

    # Again under the lock: bandata may have created a list during the confirmation
    drop_current

    # Not restored, shared with other software: ports.conf, apache2.conf,
    # security.conf, mpm_prefork.conf and php.ini
    for restore_item in \
        "$CONFIG_DIR" \
        "$WEB_ROOT" \
        "$proxymon_env" \
        "$REPORT_PATH" \
        "$REPORT_STATS_PATH" \
        "$SQUIDMON_CONFIG" \
        "$TOOL_REPORT_DIR" \
        "$LLM_ENV_FILE" \
        "${stage}${ACL_PATH}"/mac-*.txt \
        "$ACL_SQUID_PATH" \
        "$ACL_BANDATA_PATH" \
        "$ALLOW_LIST" \
        "$BLOCK_LIST_DAY" \
        "$BLOCK_LIST_WEEK" \
        "$BLOCK_LIST_MONTH" \
        /etc/apache2/sites-available/proxymon.conf \
        /etc/apache2/sites-available/warning.conf \
        /etc/logrotate.d/bandata \
        /etc/logrotate.d/proxymon \
        /etc/cron.d/proxymon
    do
        restore_item="${restore_item#"$stage"}"
        [ -e "${stage}${restore_item}" ] || continue
        # Already copied with its folder
        case "$restore_item" in "$CONFIG_DIR"/*|"$WEB_ROOT"/*) continue ;; esac
        if ! mkdir -p -- "$(dirname "$restore_item")" \
           || ! cp -a --remove-destination -T -- "${stage}${restore_item}" "$restore_item"; then
            log "ERROR: [1/2] cannot restore $(basename "$restore_item")"
            log "ERROR: [2/2] restore incomplete; run --restore again -abort"
            exit 1
        fi
    done
    exec 202>&-

    if ! apache2ctl configtest >/dev/null 2>&1; then
        log "ERROR: [1/2] Apache rejects the configuration of this backup"
        log "ERROR: [2/2] run --restore with a known good backup -abort"
        exit 1
    fi
    # A failed update leaves apache2 stopped
    if [ -e /etc/cron.d/proxymon.update-disabled ] && systemctl is-enabled --quiet apache2; then
        systemctl start apache2 || log "WARNING: cannot start apache2 -alert"
    fi
    # A failed update leaves the project cron paused; the restored one replaces it
    if [ -e "${stage}/etc/cron.d/proxymon" ]; then
        rm -f -- /etc/cron.d/proxymon.update-disabled || log "WARNING: cannot clear paused cron -alert"
    fi
    if systemctl is-active --quiet apache2; then
        systemctl reload apache2 || log "WARNING: cannot reload apache2 -alert"
    fi
    if systemctl is-active --quiet squid; then
        systemctl reload squid || log "WARNING: cannot reload squid -alert"
    fi
    for port in "${PANEL_PORT:-}" "${WARNING_PORT:-}"; do
        grep -qE "^[[:space:]]*Listen[[:space:]]+([^[:space:]]+:)?${port}([[:space:]]|$)" /etc/apache2/ports.conf \
            || log "WARNING: port $port is off; run pmsetup.sh --update -alert"
    done
    prune_backups
    log "INFO: restored the backup of $stamp"
}

# ------------------------------------------------------------------------------
# ENV
# ------------------------------------------------------------------------------

# PERMS
# Owner and mode of every .env this script reads
env_specs=("$proxymon_env root:www-data 640")
# --restore must work when this file is missing or damaged
if [ "${1:-}" = "--restore" ]; then env_specs=(); fi
for env_spec in "${env_specs[@]}"; do
    read -r env_path env_owner_want env_perms_want <<< "$env_spec"
    if [ ! -f "$env_path" ]; then
        log "ERROR: $(basename "$env_path") not found -abort"
        exit 1
    fi
    env_owner=$(stat -c '%U:%G' "$env_path" 2>/dev/null)
    env_perms=$(stat -c '%a' "$env_path" 2>/dev/null)
    if [[ "$env_owner" != "$env_owner_want" ]] \
       || [[ "$env_perms" != "$env_perms_want" ]]; then
        if chown "$env_owner_want" "$env_path" 2>/dev/null \
           && chmod "$env_perms_want" "$env_path" 2>/dev/null; then
            log "INFO: $(basename "$env_path") perms fixed -fixed"
        else
            log "ERROR: cannot fix $(basename "$env_path") perms -abort"
            exit 1
        fi
    fi
done
unset env_specs env_spec env_path env_owner_want env_perms_want
unset env_owner env_perms

# LOAD_CONF
# Load the shared Proxymon environment reader
if ! source "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/proxymonenv.sh" 2>/dev/null; then
    log "ERROR: cannot load proxymonenv.sh -abort"
    exit 1
fi
# LOAD
# Use the fixed backup directory if restoring with a damaged environment file
env_loaded=1
if [ "${1:-}" = "--restore" ]; then
    load_proxymon_env "$proxymon_env" || env_loaded=0
    BACKUP_DIR="/etc/bak/proxymon"
else
    load_proxymon_env "$proxymon_env" || { log "ERROR: cannot load proxymon.env -abort"; exit 1; }
fi

backup_dir="/etc/bak/proxymon"
if { [ "${1:-}" != "--restore" ] && ! grep -q "^BACKUP_DIR=" "$proxymon_env"; } \
   || [[ "${BACKUP_DIR:-}" != "$backup_dir" ]] \
   || [[ "$(readlink -m -- "$backup_dir")" != "$backup_dir" ]]; then
    log "ERROR: BACKUP_DIR must be $backup_dir -abort"
    exit 1
fi

# KEY CHECK
# Validate path keys and allow restore to use paths from the backup
key_errors=()
check_env_keys "$proxymon_env"
env_valid=1
if [ "${1:-}" = "--restore" ]; then
    # A damaged file does not stop --restore: it takes the paths of the backup
    (( env_loaded && ${#key_errors[@]} == 0 )) || env_valid=0
    key_errors=()
fi
if (( ${#key_errors[@]} > 0 )); then
    for key_error in "${key_errors[@]}"; do
        log "WARNING: $key_error -alert"
    done
    log "ERROR: ${#key_errors[@]} key(s) invalid in $(basename "$proxymon_env") -abort"
    exit 1
fi
unset key_errors key_error

installed_path="${CONFIG_DIR:-}/tools/$(basename "$0")"

# ------------------------------------------------------------------------------
# ACTIONS
# ------------------------------------------------------------------------------

case "${1:-}" in
    --install)
        log "INFO: pmbk start..."
        register_cron || exit 1
        log "INFO: pmbk done"
        exit 0
        ;;
    --uninstall)
        log "INFO: pmbk start..."
        deregister_cron || exit 1
        log "INFO: pmbk done"
        exit 0
        ;;
    --restore)
        log "INFO: pmbk start..."
        do_restore
        log "INFO: pmbk done"
        exit 0
        ;;
    "")
        log "INFO: pmbk start..."
        ;;
    *)
        log "ERROR: invalid option -abort"
        echo "Usage: $(basename "$0") [--install|--uninstall|--restore]"
        echo "Without arguments: create a backup"
        exit 1
        ;;
esac

# ------------------------------------------------------------------------------
# BACKUP
# ------------------------------------------------------------------------------

do_backup
prune_backups

# ------------------------------------------------------------------------------
# END
# ------------------------------------------------------------------------------

log "INFO: pmbk done"
