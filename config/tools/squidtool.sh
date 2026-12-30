#!/bin/bash
# maravento.com
#
################################################################################
#
# squidtool -- Squid log analysis for proxymon
# FILE: tools/squidtool.sh
#
# USAGE:
# COMMAND                 ACTION
# sudo bash squidtool.sh  Interactive menu
#
# LOG: /etc/proxymon/tools/squidtool.log
#
################################################################################

set -uo pipefail

# root check
if [ "$(id -u)" != "0" ]; then
    echo "$(date '+%Y-%m-%d %H:%M:%S') ERROR: This script must be run as root -abort" >&2
    exit 1
fi

# ------------------------------------------------------------------------------
# REQUIREMENTS
# ------------------------------------------------------------------------------

# awk is a command, not a package: check it before its first use
command -v awk >/dev/null 2>&1 || { echo "$(date '+%Y-%m-%d %H:%M:%S') ERROR: awk not found -abort" >&2; exit 1; }

# prevent overlapping runs
script_lock="/var/lock/$(basename "$0" .sh).lock"
(umask 077; : >> "$script_lock") || {
    echo "$(date '+%Y-%m-%d %H:%M:%S') ERROR: cannot open $(basename "$script_lock") -abort" >&2
    exit 1
}
exec 200>"$script_lock"
if ! flock -n 200; then
    echo "$(date '+%Y-%m-%d %H:%M:%S') ERROR: script $(basename "$0") is already running -abort" >&2
    exit 1
fi

# logging
script_dir="$(cd "$(dirname "$(realpath "$0")")" && pwd)"
log_file="$script_dir/squidtool.log"
{ > "$log_file"; } 2>/dev/null || true
log() {
    local log_msg="$(date '+%Y-%m-%d %H:%M:%S') $1"
    echo "$log_msg" >> "$log_file" 2>/dev/null || true
    if [[ "$1" == ERROR:* ]]; then
        echo "$log_msg" >&2
    else
        echo "$log_msg"
    fi
}

# Function: Report whether a package is installed, not merely residual
package_installed() {
    [ "$(dpkg-query -W -f='${db:Status-Status}' "$1" 2>/dev/null)" = installed ]
}

# dependencies
for dep_pkg in gzip grep coreutils util-linux sed; do
    if ! package_installed "$dep_pkg"; then
        log "ERROR: dependency '$dep_pkg' is not installed -abort"
        exit 1
    fi
done

# dependencies (squid or squid-openssl)
if ! package_installed squid && ! package_installed squid-openssl; then
    log "ERROR: 'squid' or 'squid-openssl' is not installed -abort"
    exit 1
fi

# ------------------------------------------------------------------------------
# VARIABLES
# ------------------------------------------------------------------------------

# validation - one variable per thing validated; use directly with =~
UH_IPV4='^(25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9][0-9]|[0-9])\.(25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9][0-9]|[0-9])\.(25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9][0-9]|[0-9])\.(25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9][0-9]|[0-9])$'
UH_UINT='^(0|[1-9][0-9]*)$'
# validation - signed integer only; use directly with =~
UH_SINT='^(0|-?[1-9][0-9]*)$'
UH_MAX=9223372036854775807
UH_MIN=-9223372036854775808

proxymon_env="/etc/proxymon/proxymon.env"

# ------------------------------------------------------------------------------
# FUNCTIONS
# ------------------------------------------------------------------------------

ask_ip() {
    local ip_answer
    read -r -p "IP address (enter for all): " ip_answer
    if [ -n "$ip_answer" ] && ! [[ "$ip_answer" =~ $UH_IPV4 ]]; then
        log "INFO: invalid IP '$ip_answer' -skip" >&2
        return 1
    fi
    printf '%s' "$ip_answer"
}

# validation - integer is representable as a signed 64-bit value
uh_fits() {
    local value="${1-}" limit
    [[ "$value" =~ $UH_SINT ]] || return 1
    if [[ "${value:0:1}" == - ]]; then
        limit="${UH_MIN#-}"
        value="${value#-}"
    else
        limit="$UH_MAX"
    fi
    (( ${#value} < ${#limit} )) && return 0
    (( ${#value} > ${#limit} )) && return 1
    [[ "$value" > "$limit" ]] && return 1
    return 0
}

# calculation - checked signed 64-bit arithmetic, no external process
uh_calc() {
    local op="${1-}" a="${2-}" b="${3-}" product
    [ "$#" -eq 3 ] || return 1
    uh_fits "$a" || return 1
    uh_fits "$b" || return 1
    case "$op" in
        add)
            (( b > 0 && a > UH_MAX - b )) && return 1
            (( b < 0 && a < UH_MIN - b )) && return 1
            printf '%s\n' "$(( a + b ))"
            ;;
        sub)
            (( b < 0 && a > UH_MAX + b )) && return 1
            (( b > 0 && a < UH_MIN + b )) && return 1
            printf '%s\n' "$(( a - b ))"
            ;;
        mul)
            if (( a == 0 || b == 0 )); then
                printf '%s\n' 0
                return 0
            fi
            if (( b == -1 )); then
                (( a == UH_MIN )) && return 1
                printf '%s\n' "$(( -a ))"
                return 0
            fi
            if (( a == -1 )); then
                (( b == UH_MIN )) && return 1
                printf '%s\n' "$(( -b ))"
                return 0
            fi
            product=$(( a * b ))
            (( product / b != a )) && return 1
            printf '%s\n' "$product"
            ;;
        div)
            (( b == 0 )) && return 1
            (( a == UH_MIN && b == -1 )) && return 1
            printf '%s\n' "$(( a / b ))"
            ;;
        mod)
            (( b == 0 )) && return 1
            printf '%s\n' "$(( a % b ))"
            ;;
        *)
            return 1
            ;;
    esac
    return 0
}

# Prints the epoch before which entries are ignored, or 0 for no limit.
# $1 is the default shown to the user: a number of hours, or "all".
ask_cutoff() {
    local default_hours="$1" hours_answer now_epoch hours_seconds cutoff_epoch
    if [ "$default_hours" = "all" ]; then
        read -r -p "Hours to analyze, e.g. 24, 48, 72 (enter for all history): " hours_answer
        [ -z "$hours_answer" ] && { printf '0'; return 0; }
    else
        read -r -p "Hours to analyze, e.g. 24, 48, 72 (enter for $default_hours): " hours_answer
        hours_answer="${hours_answer:-$default_hours}"
    fi
    # The length test runs first so [ cannot overflow on a long digit string.
    # 876000 hours are one hundred years, far beyond any Squid log.
    if ! [[ "$hours_answer" =~ $UH_UINT ]] || [ "${#hours_answer}" -gt 7 ] \
        || [ "$hours_answer" -lt 1 ] || [ "$hours_answer" -gt 876000 ]; then
        # Callers read this function through $(...), so stdout must carry the
        # timestamp alone. The notice goes to stderr and still reaches the log.
        log "WARNING: invalid hours '$hours_answer' -fallback" >&2
        hours_answer=72
    fi
    # The epoch is read in an assignment, because arithmetic would turn a
    # failing date into a zero and yield a negative cutoff with success.
    now_epoch=$(date +%s) || return 1
    if ! hours_seconds=$(uh_calc mul "$hours_answer" 3600) \
        || ! cutoff_epoch=$(uh_calc sub "$now_epoch" "$hours_seconds"); then
        log "WARNING: hours '$hours_answer' out of range -fallback" >&2
        cutoff_epoch=$(( now_epoch - 72 * 3600 ))
    fi
    printf '%s' "$cutoff_epoch"
}

cutoff_label() {
    local cutoff="$1" cutoff_date
    if [ "$cutoff" -eq 0 ]; then
        printf 'all history'
    else
        cutoff_date=$(date -d "@$cutoff" '+%Y-%m-%d %H:%M') || return 1
        printf 'since %s' "$cutoff_date"
    fi
}

# Counts the non-empty lines read from stdin. grep exits 1 when nothing
# matched, which is a count of zero, so only a higher status is an error.
count_lines() {
    local line_count grep_rc
    line_count=$(grep -c .)
    grep_rc=$?
    [ "$grep_rc" -le 1 ] || return 1
    printf '%s' "$line_count"
}

html_escape() {
    sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'
}

# Marks the searched text inside already escaped lines. The term is escaped
# as HTML, so it matches what the line now holds. It reaches awk through
# ENVIRON, which keeps backslashes, and is compared as plain bytes, ignoring
# case. The term is tried first, so a term holding & or < still matches.
# Otherwise an HTML entity is copied whole, so it is never cut by a mark.
highlight_term() {
    local term_escaped
    term_escaped=$(printf '%s' "$1" | html_escape) || return 1
    [ -z "$term_escaped" ] && { cat; return 0; }
    HL_TERM="$term_escaped" LC_ALL=C awk '
        BEGIN { term = tolower(ENVIRON["HL_TERM"]); size = length(term) }
        {
            line = $0; out = ""; i = 1; end = length(line)
            while (i <= end) {
                if (tolower(substr(line, i, size)) == term) {
                    out = out "<mark>" substr(line, i, size) "</mark>"; i += size
                } else if (tolower(substr(line, i, 5)) == "&amp;") {
                    out = out substr(line, i, 5); i += 5
                } else if (tolower(substr(line, i, 4)) == "&lt;" || tolower(substr(line, i, 4)) == "&gt;") {
                    out = out substr(line, i, 4); i += 4
                } else {
                    out = out substr(line, i, 1); i++
                }
            }
            print out
        }'
}

# Turns the leading epoch of a Squid line (1766040085.123) into local time
# (Thu Dec 18 01:41:25 2025). Lines without it, as in cache.log, pass as
# they are. LC_ALL=C keeps English day and month names.
epoch_to_local() {
    local LC_ALL=C line
    while IFS= read -r line || [ -n "$line" ]; do
        if [[ "$line" =~ ^([0-9]+)\.[0-9]+ ]]; then
            printf '%(%a %b %e %H:%M:%S %Y)T%s\n' "$((10#${BASH_REMATCH[1]}))" \
                "${line#"${BASH_REMATCH[0]}"}"
        else
            printf '%s\n' "$line"
        fi
    done
}

html_open() {
    local page_title="$1"
    cat <<EOF
<!DOCTYPE html>
<html lang='en'>
<head>
<meta charset='UTF-8'>
<meta name='viewport' content='width=device-width, initial-scale=1.0'>
<title>$page_title</title>
<style>
body { font-family: 'Segoe UI', sans-serif; background: #f5f7fa; color: #333; margin: 0; padding: 20px; }
.container { max-width: 1200px; margin: 0 auto; background: white; border-radius: 10px; padding: 30px; box-shadow: 0 4px 20px rgba(0,0,0,0.1); }
h1 { text-align: center; color: #2c3e50; margin-bottom: 30px; font-size: 2.5em; }
.stat-card { background: #fff; padding: 20px; border-radius: 8px; box-shadow: 0 2px 10px rgba(0,0,0,0.1); border-left: 4px solid #3498db; margin-bottom: 20px; }
.metric { display: flex; justify-content: space-between; padding: 8px 0; border-bottom: 1px solid #f1f1f1; }
.metric:last-child { border-bottom: none; }
.metric-name { font-weight: 600; color: #555; }
.metric-value { color: #27ae60; font-weight: bold; }
.alert { color: #e74c3c; font-weight: bold; }
table { width: 100%; border-collapse: collapse; margin: 20px 0; background: white; border-radius: 8px; overflow: hidden; }
th, td { padding: 12px 15px; text-align: left; border-bottom: 1px solid #f1f1f1; }
th { background: #3498db; color: white; font-weight: 600; }
tr:nth-child(even) { background-color: #f8f9fa; }
tr:hover { background-color: #e3f2fd; }
pre { background: #f8f9fa; padding: 15px; border-radius: 8px; overflow-x: auto; font-size: 0.9em; line-height: 1.4; }
mark { background: #ffe08a; color: #333; padding: 0 2px; border-radius: 2px; }
.section-title { color: #2c3e50; font-size: 1.5em; margin: 30px 0 15px 0; padding-bottom: 10px; border-bottom: 2px solid #3498db; }
.timestamp { text-align: center; color: #777; margin-top: 30px; font-style: italic; }
</style>
</head>
<body>
<div class='container'>
<h1>$page_title</h1>
EOF
}

html_close() {
    local generated_at
    generated_at=$(date '+%Y-%m-%d %H:%M:%S') || return 1
    cat <<EOF
<p class='timestamp'>Generated on $generated_at</p>
</div>
</body>
</html>
EOF
}

# Leaves the report readable by the panel and prints where to open it
publish_report() {
    local report_tmp="$1" report_file="$2" server_ip
    if ! chown root:root "$report_tmp"; then
        rm -f -- "$report_tmp"
        log "ERROR: cannot set owner and group: $(basename "$report_file") -abort"
        exit 1
    fi
    if ! chmod 644 "$report_tmp"; then
        rm -f -- "$report_tmp"
        log "ERROR: cannot set $(basename "$report_file") permissions -abort"
        exit 1
    fi
    if ! mv -fT -- "$report_tmp" "$report_file"; then
        rm -f -- "$report_tmp"
        log "ERROR: cannot publish $(basename "$report_file") -abort"
        exit 1
    fi
    server_ip=$(grep -oP "^Listen \K[0-9.]+(?=:${PANEL_PORT})" /etc/apache2/ports.conf 2>/dev/null | head -1)
    server_ip="${server_ip:-localhost}"
    echo "Report: http://${server_ip}:${PANEL_PORT}/proxymon/squidtool/$(basename "$report_file")"
    echo "File  : $report_file"
}

# TRAFFIC
# Requests per IP and domain over the period, most active first
report_traffic() {
    local target_ip cutoff rows row_count alert_count filter_rc block_rc report_tmp
    target_ip=$(ask_ip) || return
    if ! cutoff=$(ask_cutoff 72); then
        log "ERROR: cannot resolve traffic period -abort"
        exit 1
    fi

    log "INFO: traffic report -- ip=${target_ip:-all} cutoff=$cutoff"

    if ! rows=$(zcat -f "$SQUID_LOG_FILE"* | awk -v cutoff="$cutoff" -v ip="$target_ip" '
        $1 > cutoff {
            if (ip != "" && $3 != ip) next
            if (match($7, /https?:\/\/[^\/]+/)) {
                host = substr($7, RSTART, RLENGTH)
                sub(/^https?:\/\//, "", host)
                sub(/:[0-9]+$/, "", host)
                if (host != "") { print $3, host }
            }
            else if ($7 ~ /^[^\/]+:[0-9]+$/) { host = $7; sub(/:[0-9]+$/, "", host); print $3, host }
        }' | sort | uniq -c | sort -nr); then
        log "ERROR: cannot analyze access logs -abort"
        exit 1
    fi

    if [ -n "$target_ip" ]; then
        rows=$(printf '%s\n' "$rows" | awk 'NF >= 3')
    else
        rows=$(printf '%s\n' "$rows" | awk -v min="$SQUIDTOOL_MIN_HITS" 'NF >= 3 && $1 + 0 >= min')
    fi
    # fi carries the status of the branch that ran, so one test covers both.
    filter_rc=$?
    if [ "$filter_rc" -ne 0 ]; then
        log "ERROR: cannot filter traffic rows -abort"
        exit 1
    fi

    if ! row_count=$(printf '%s' "$rows" | count_lines); then
        log "ERROR: cannot count traffic rows -abort"
        exit 1
    fi
    if ! alert_count=$(printf '%s\n' "$rows" |
        awk -v th="$SQUIDTOOL_ALERT_THRESHOLD" 'NF >= 3 && $1 + 0 >= th' | count_lines); then
        log "ERROR: cannot count traffic alerts -abort"
        exit 1
    fi

    # The subshell carries set -e, so any failing write or helper ends it. The
    # status is read on the next line, because bash would disable set -e if the
    # subshell hung from a || list. The period is resolved before the block,
    # since set -e ignores a failing substitution used as an argument.
    report_tmp=$(mktemp "$TOOL_REPORT_DIR/.squid_traffic.XXXXXX") || {
        log "ERROR: cannot create temporary report -abort"; exit 1; }
    (
        set -e
        period_label=$(cutoff_label "$cutoff")
        html_open "Squid Traffic Report"
        echo "<div class='stat-card'>"
        echo "<div class='metric'><span class='metric-name'>IP address</span><span class='metric-value'>${target_ip:-all}</span></div>"
        echo "<div class='metric'><span class='metric-name'>Period</span><span class='metric-value'>${period_label}</span></div>"
        echo "<div class='metric'><span class='metric-name'>Rows</span><span class='metric-value'>${row_count}</span></div>"
        if [ "$alert_count" -gt 0 ]; then
            echo "<div class='metric'><span class='metric-name'>${SQUIDTOOL_ALERT_THRESHOLD} requests or more</span><span class='metric-value alert'>${alert_count}</span></div>"
        fi
        echo "</div>"
        if [ "$row_count" -eq 0 ]; then
            echo "<p>No requests found for selected period.</p>"
        else
            echo "<table><tr><th>Requests</th><th>IP</th><th>Domain</th></tr>"
            printf '%s\n' "$rows" | html_escape | awk -v th="$SQUIDTOOL_ALERT_THRESHOLD" 'NF >= 3 {
                printf "<tr><td%s>%s</td><td>%s</td><td>%s</td></tr>\n", ($1 + 0 >= th ? " class=\"alert\"" : ""), $1, $2, $3
            }'
            echo "</table>"
        fi
        html_close
    ) > "$report_tmp"
    block_rc=$?
    if [ "$block_rc" -ne 0 ]; then
        rm -f -- "$report_tmp"
        log "ERROR: cannot write $(basename "$traffic_html") -abort"
        exit 1
    fi

    log "INFO: traffic rows=$row_count alerts=$alert_count"
    publish_report "$report_tmp" "$traffic_html"
}

# SEARCH
# Occurrences of a term in access.log and cache.log, rotated files included
report_search() {
    local search_term target_ip cutoff cutoff_text access_hits cache_hits access_count
    local cache_count block_rc report_tmp
    read -r -p "Enter the text to search (e.g. google): " search_term
    if [ -z "$search_term" ]; then
        log "INFO: no search term given -skip"
        return
    fi
    target_ip=$(ask_ip) || return
    if ! cutoff=$(ask_cutoff all) \
        || ! cutoff_text=$(date -d "@$cutoff" '+%Y/%m/%d %H:%M:%S'); then
        log "ERROR: cannot resolve search period -abort"
        exit 1
    fi

    log "INFO: [1/2] search '$search_term'"
    log "INFO: [2/2] ip=${target_ip:-all} since $cutoff_text"

    if ! access_hits=$(
        zcat -f "$SQUID_LOG_FILE"* \
            | awk -v cutoff="$cutoff" -v ip="$target_ip" '$1 > cutoff { if (ip == "" || $3 == ip) print }' \
            | grep -a -i -F -- "$search_term" \
            | epoch_to_local
        pipe_status=("${PIPESTATUS[@]}")
        (( pipe_status[0] == 0 && pipe_status[1] == 0 &&
           pipe_status[2] <= 1 && pipe_status[3] == 0 ))
    ); then
        log "ERROR: cannot search access logs -abort"
        exit 1
    fi

    # cache.log carries no client IP, so the IP filter does not apply to it
    if ! cache_hits=$(
        zcat -f "$cache_log_file"* \
            | awk -v cutoff="$cutoff_text" '$1 !~ /^[0-9][0-9][0-9][0-9]\/[0-9][0-9]\/[0-9][0-9]$/ || ($1 " " $2) >= cutoff' \
            | grep -a -i -F -- "$search_term" \
            | epoch_to_local
        pipe_status=("${PIPESTATUS[@]}")
        (( pipe_status[0] == 0 && pipe_status[1] == 0 &&
           pipe_status[2] <= 1 && pipe_status[3] == 0 ))
    ); then
        log "ERROR: cannot search cache log -abort"
        exit 1
    fi

    if ! access_count=$(printf '%s' "$access_hits" | count_lines); then
        log "ERROR: cannot count access log matches -abort"
        exit 1
    fi
    if ! cache_count=$(printf '%s' "$cache_hits" | count_lines); then
        log "ERROR: cannot count cache log matches -abort"
        exit 1
    fi

    # The subshell carries set -e, so any failing write or helper ends it. The
    # status is read on the next line, because bash would disable set -e if the
    # subshell hung from a || list. The term and the period are resolved before
    # the block, since set -e ignores a failing substitution used as an argument.
    report_tmp=$(mktemp "$TOOL_REPORT_DIR/.squid_search.XXXXXX") || {
        log "ERROR: cannot create temporary report -abort"; exit 1; }
    (
        set -e
        term_label=$(printf '%s' "$search_term" | html_escape)
        period_label=$(cutoff_label "$cutoff")
        html_open "Squid Search Report"
        echo "<div class='stat-card'>"
        echo "<div class='metric'><span class='metric-name'>Term</span><span class='metric-value'>${term_label}</span></div>"
        echo "<div class='metric'><span class='metric-name'>IP address</span><span class='metric-value'>${target_ip:-all}</span></div>"
        echo "<div class='metric'><span class='metric-name'>Period</span><span class='metric-value'>${period_label}</span></div>"
        echo "<div class='metric'><span class='metric-name'>access.log matches</span><span class='metric-value'>${access_count}</span></div>"
        echo "<div class='metric'><span class='metric-name'>cache.log matches</span><span class='metric-value'>${cache_count}</span></div>"
        echo "</div>"
        echo "<p class='section-title'>access.log</p>"
        if [ "$access_count" -eq 0 ]; then
            echo "<p>No matches found.</p>"
        else
            echo "<pre>"
            printf '%s\n' "$access_hits" | html_escape | highlight_term "$search_term"
            echo "</pre>"
        fi
        echo "<p class='section-title'>cache.log</p>"
        if [ "$cache_count" -eq 0 ]; then
            echo "<p>No matches found.</p>"
        else
            echo "<pre>"
            printf '%s\n' "$cache_hits" | html_escape | highlight_term "$search_term"
            echo "</pre>"
        fi
        html_close
    ) > "$report_tmp"
    block_rc=$?
    if [ "$block_rc" -ne 0 ]; then
        rm -f -- "$report_tmp"
        log "ERROR: cannot write $(basename "$search_html") -abort"
        exit 1
    fi

    log "INFO: search access=$access_count cache=$cache_count"
    publish_report "$report_tmp" "$search_html"
}

# ------------------------------------------------------------------------------
# ENV
# ------------------------------------------------------------------------------

# PERMS
# Owner and mode of every .env this script reads
env_specs=("$proxymon_env root:www-data 640")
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
# Read known key=value pairs from a config file, without sourcing it
source "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/proxymonenv.sh"

# LOAD
# Reads proxymon.env and derives the report paths from its values.
# A file that cannot be read aborts the run here.
load_proxymon_env "$proxymon_env" || { log "ERROR: cannot load proxymon.env -abort"; exit 1; }
traffic_html="$TOOL_REPORT_DIR/squid_traffic.html"
search_html="$TOOL_REPORT_DIR/squid_search.html"

# KEY CHECK
# Collect every failure first, then decide -- a single abort reports them all
key_errors=()
for env_key in SQUID_LOG_DIR SQUID_LOG_FILE TOOL_REPORT_DIR PANEL_PORT SQUIDTOOL_MIN_HITS SQUIDTOOL_ALERT_THRESHOLD; do
    if ! grep -q "^${env_key}=" "$proxymon_env"; then
        key_errors+=("$env_key missing line")
    elif [[ -z "${!env_key:-}" ]]; then
        key_errors+=("$env_key not set")
    elif [[ " SQUID_LOG_DIR SQUID_LOG_FILE TOOL_REPORT_DIR " == *" $env_key "* ]] \
         && [[ "${!env_key}" != /* || "${!env_key}" == / ]]; then
        key_errors+=("$env_key invalid absolute path")
    elif [[ "$env_key" == SQUIDTOOL_MIN_HITS || "$env_key" == SQUIDTOOL_ALERT_THRESHOLD ]] \
         && ! [[ "${!env_key}" =~ $UH_UINT ]]; then
        key_errors+=("$env_key invalid integer")
    elif [ "$env_key" = PANEL_PORT ] && { checked_port="${!env_key}"; ! [[ "$checked_port" =~ $UH_UINT ]] || [ "${#checked_port}" -gt 5 ] || [ "$checked_port" -lt 1 ] || [ "$checked_port" -gt 65535 ]; }; then
        key_errors+=("$env_key invalid port")
    fi
done
if (( ${#key_errors[@]} > 0 )); then
    for key_error in "${key_errors[@]}"; do
        log "WARNING: $key_error -alert"
    done
    log "ERROR: ${#key_errors[@]} key(s) invalid in $(basename "$proxymon_env") -abort"
    exit 1
fi
unset key_errors key_error env_key checked_port

cache_log_file="$SQUID_LOG_DIR/cache.log"

# ------------------------------------------------------------------------------
# REPORT PATHS
# ------------------------------------------------------------------------------

# REPORT DIR
# Root owns the whole chain down to the reports, so nothing else can swap a
# path for a symlink while this script writes. Apache serves them through
# an Alias in proxymon.conf and only needs read access.
if ! mkdir -p "$TOOL_REPORT_DIR"; then
    log "ERROR: cannot create $TOOL_REPORT_DIR -abort"
    exit 1
fi
if ! chown root:root "$TOOL_REPORT_DIR"; then
    log "ERROR: TOOL_REPORT_DIR: cannot set owner/group -abort"
    exit 1
fi
if ! chmod 755 "$TOOL_REPORT_DIR"; then
    log "ERROR: TOOL_REPORT_DIR: cannot set permissions -abort"
    exit 1
fi

# ACCESS LOG
# Every report below reads this file, so a path that no longer matches the
# filesystem produces an empty report instead of an error.
if ! ls "$SQUID_LOG_FILE"* >/dev/null 2>&1; then
    log "ERROR: access log not found in $SQUID_LOG_DIR -abort"
    exit 1
fi

# ------------------------------------------------------------------------------
# MENU
# ------------------------------------------------------------------------------

show_menu() {
    local option
    while true; do
        echo ""
        echo "==== Squid Analysis Tool ===="
        echo "1) Traffic report by IP and domain"
        echo "2) Log search in access.log and cache.log"
        echo "3) Exit"
        read -r -p "Select option (enter for 3): " option
        echo ""
        option="${option:-3}"
        case "$option" in
            1) report_traffic ;;
            2) report_search ;;
            3) return 0 ;;
            *) log "INFO: invalid option -retry" ;;
        esac
    done
}

# ------------------------------------------------------------------------------
# END
# ------------------------------------------------------------------------------

log "INFO: squidtool start..."
show_menu
log "INFO: squidtool done"
