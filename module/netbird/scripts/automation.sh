#!/system/bin/sh

DIR=$(dirname "$(realpath "$0")")
. "$DIR/../settings.sh"

RULE_DIR="$NB_DIR/automation/rules"
JOURNAL="$NB_RUN_DIR/automation.log"
LOCK_DIR="$NB_RUN_DIR/automation.lock"

valid_id() {
  case "${1:-}" in
    auto-[a-f0-9][a-f0-9][a-f0-9][a-f0-9][a-f0-9][a-f0-9][a-f0-9][a-f0-9]) return 0 ;;
  esac
  return 1
}

valid_name() {
  [ -n "${1:-}" ] && [ "${#1}" -le 192 ] || return 1
  name_tab="$(printf '\t')"
  name_cr="$(printf '\r')"
  name_lf="$(printf '\nx')"
  name_lf="${name_lf%x}"
  case "$1" in *'='*|*"$name_tab"*|*"$name_cr"*|*"$name_lf"*) return 1 ;; esac
}

valid_action() {
  case "${1:-}" in connect|disconnect|notify) return 0 ;; esac
  return 1
}

valid_peer_fqdn() {
  case "${1:-}" in
    ''|*[!A-Za-z0-9._-]*) return 1 ;;
  esac
  [ "${#1}" -le 192 ]
}

valid_condition() {
  case "${1:-}" in
    peer-online:*) valid_peer_fqdn "${1#peer-online:}" ;;
    peer-offline:*) valid_peer_fqdn "${1#peer-offline:}" ;;
    peer-type:*)
      peer_condition_rest="${1#peer-type:}"
      case "$peer_condition_rest" in *:*) ;; *) return 1 ;; esac
      peer_condition_fqdn="${peer_condition_rest%:*}"
      peer_condition_type="${peer_condition_rest##*:}"
      case "$peer_condition_type" in P2P|Relayed) ;; *) return 1 ;; esac
      valid_peer_fqdn "$peer_condition_fqdn"
      ;;
    screen-on|screen-off) return 0 ;;
    screen-on:*|screen-off:*) valid_screen_duration "${1#*:}" ;;
    battery\<=*) valid_battery_threshold "${1#battery<=}" ;;
    battery\>=*) valid_battery_threshold "${1#battery>=}" ;;
    power:charging|power:battery) return 0 ;;
    range:*) valid_range "$1" ;;
    *) valid_schedule "$1" ;;
  esac
}

valid_range() {
  case "${1:-}" in range:*) ;; *) return 1 ;; esac
  range_body="${1#range:}"
  case "$range_body" in *-*) ;; *) return 1 ;; esac
  range_start="${range_body%-*}"
  range_end="${range_body#*-}"
  case "$range_start" in [01][0-9]:[0-5][0-9]|2[0-3]:[0-5][0-9]) ;; *) return 1 ;; esac
  case "$range_end" in [01][0-9]:[0-5][0-9]|2[0-3]:[0-5][0-9]) ;; *) return 1 ;; esac
  [ "$range_start" != "$range_end" ]
}

valid_schedule() {
  case "${1:-}" in
    once:????-??-??T??:??|daily:??:??|weekdays:??:??|weekly:[1-7]@??:??) ;;
    *) return 1 ;;
  esac
  case "$1" in
    once:*) schedule_time="${1#*T}" ;;
    weekly:*) schedule_time="${1##*@}" ;;
    *) schedule_time="${1#*:}" ;;
  esac
  case "$schedule_time" in
    [01][0-9]:[0-5][0-9]|2[0-3]:[0-5][0-9]) ;;
    *) return 1 ;;
  esac
  if [ "${1%%:*}" = once ]; then
    schedule_date="${1#once:}"
    schedule_date="${schedule_date%T*}"
    case "$schedule_date" in ????-??-??) ;; *) return 1 ;; esac
    parsed_date="$(date -d "$schedule_date" '+%Y-%m-%d' 2>/dev/null || true)"
    [ "$parsed_date" = "$schedule_date" ] || return 1
  fi
  return 0
}

valid_screen_duration() {
  case "${1:-}" in ''|*[!0-9]*|0[0-9]*) return 1 ;; esac
  [ "${#1}" -le 5 ] && [ "$1" -le 86400 ]
}

valid_battery_threshold() {
  case "${1:-}" in ''|*[!0-9]*|0[0-9]*) return 1 ;; esac
  [ "${#1}" -le 3 ] && [ "$1" -le 100 ]
}

acquire_lock() {
  mkdir -p "$NB_RUN_DIR" "$RULE_DIR"
  lock_attempt=0
  while ! mkdir "$LOCK_DIR" 2>/dev/null; do
    if [ -f "$LOCK_DIR/pid" ]; then
      lock_owner="$(cat "$LOCK_DIR/pid" 2>/dev/null || true)"
      case "$lock_owner" in ''|*[!0-9]*) lock_owner=0 ;; esac
      if [ "$lock_owner" -gt 0 ] && ! kill -0 "$lock_owner" >/dev/null 2>&1; then
        rm -f "$LOCK_DIR/pid"
        rmdir "$LOCK_DIR" 2>/dev/null || true
      fi
    fi
    lock_attempt=$((lock_attempt + 1))
    [ "$lock_attempt" -lt 20 ] || return 1
    sleep 1
  done
  echo "$$" > "$LOCK_DIR/pid"
  trap 'rm -f "$LOCK_DIR/pid"; rmdir "$LOCK_DIR" 2>/dev/null || true' EXIT HUP INT TERM
}

release_lock() {
  trap - EXIT HUP INT TERM
  rm -f "$LOCK_DIR/pid"
  rmdir "$LOCK_DIR" 2>/dev/null || true
}

rule_file() {
  valid_id "$1" || return 1
  printf '%s/%s.conf\n' "$RULE_DIR" "$1"
}

parse_rule() {
  parsed_id=""
  parsed_name=""
  parsed_action=""
  parsed_enabled=""
  parsed_order=""
  parsed_mode=""
  parsed_notify=0
  parsed_conditions=""
  parsed_condition_count=0
  seen="|"
  while IFS= read -r rule_line || [ -n "$rule_line" ]; do
    case "$rule_line" in *=*) ;; *) return 1 ;; esac
    rule_key="${rule_line%%=*}"
    rule_value="${rule_line#*=}"
    case "$rule_key" in
      id|name|action|enabled|mode|notify|order|priority) ;;
      condition)
        valid_condition "$rule_value" || return 1
        parsed_condition_count=$((parsed_condition_count + 1))
        [ "$parsed_condition_count" -le 8 ] || return 1
        if [ -n "$parsed_conditions" ]; then parsed_conditions="$parsed_conditions,$rule_value"; else parsed_conditions="$rule_value"; fi
        continue
        ;;
      *) return 1 ;;
    esac
    case "$seen" in *"|$rule_key|"*) return 1 ;; esac
    seen="$seen$rule_key|"
    case "$rule_key" in
      id) parsed_id="$rule_value" ;;
      name) parsed_name="$rule_value" ;;
      action) parsed_action="$rule_value" ;;
      enabled) parsed_enabled="$rule_value" ;;
      order) parsed_order="$rule_value" ;;
      priority) ;;
      mode) parsed_mode="$rule_value" ;;
      notify) parsed_notify="$rule_value" ;;
    esac
  done < "$1"
  valid_id "$parsed_id" && valid_name "$parsed_name" && valid_action "$parsed_action" || return 1
  case "$parsed_enabled" in 0|1) ;; *) return 1 ;; esac
  case "$parsed_order" in ''|[0-9]|[1-9][0-9]*) ;; *) return 1 ;; esac
  case "$parsed_mode" in all|any) ;; *) return 1 ;; esac
  case "$parsed_notify" in '' ) parsed_notify=0 ;; 0|1) ;; *) return 1 ;; esac
  [ "$parsed_condition_count" -ge 1 ] || return 1
  return 0
}

next_rule_order() {
  next_order=1
  for existing_rule in "$RULE_DIR"/*.conf; do
    [ -f "$existing_rule" ] || continue
    parse_rule "$existing_rule" || continue
    case "$parsed_order" in
      ''|*[!0-9]*) ;;
      *) [ "$parsed_order" -ge "$next_order" ] && next_order=$((parsed_order + 1)) ;;
    esac
  done
  printf '%s\n' "$next_order"
}

write_rule() {
  write_id="$1"
  write_name="$2"
  write_action_name="$3"
  write_enabled="$4"
  write_mode="$5"
  shift 5
  write_notify=0
  write_notify_seen=0
  write_condition_count=0
  write_condition_args=""
  for write_arg in "$@"; do
    if [ "$write_notify_seen" = 1 ]; then return 2; fi
    case "$write_arg" in
      0|1)
        write_notify="$write_arg"
        write_notify_seen=1
        ;;
      *)
        write_condition_count=$((write_condition_count + 1))
        [ "$write_condition_count" -le 8 ] || return 2
        valid_condition "$write_arg" || return 2
        write_condition_args="$write_condition_args $write_arg"
        ;;
    esac
  done
  [ "$write_condition_count" -ge 1 ] || return 2
  valid_name "$write_name" && valid_action "$write_action_name" || return 2
  case "$write_enabled" in 0|1) ;; *) return 2 ;; esac
  case "$write_mode" in all|any) ;; *) return 2 ;; esac
  set -- $write_condition_args
  if [ -z "$write_id" ]; then
    rule_count=0
    for existing_rule in "$RULE_DIR"/*.conf; do
      [ -f "$existing_rule" ] && rule_count=$((rule_count + 1))
    done
    [ "$rule_count" -lt 100 ] || return 1
    while :; do
      write_id="auto-$(od -An -N4 -tx1 /dev/urandom | tr -d ' \n')"
      valid_id "$write_id" || continue
      [ ! -e "$RULE_DIR/$write_id.conf" ] && break
    done
    write_order=0
  else
    valid_id "$write_id" || return 2
    [ -f "$(rule_file "$write_id")" ] || return 1
    parse_rule "$(rule_file "$write_id")" || return 1
    # Any edit (including toggling enabled) resets per-rule runtime timers so
    # stale elapsed time or thresholds cannot leak across rule changes.
    rm -f "$NB_RUN_DIR/automation.screen.$write_id" "$NB_RUN_DIR/automation.range.$write_id"
    write_order="$parsed_order"
    [ "$write_notify_seen" = 1 ] || write_notify="$parsed_notify"
  fi
  [ -n "$write_order" ] || write_order=0
  if [ "$write_order" -eq 0 ]; then
    write_order="$(next_rule_order)"
  fi
  write_tmp="$RULE_DIR/.${write_id}.$$"
  {
    printf 'id=%s\nname=%s\naction=%s\nenabled=%s\norder=%s\nmode=%s\n' \
      "$write_id" "$write_name" "$write_action_name" "$write_enabled" "$write_order" "$write_mode"
    for write_condition in "$@"; do printf 'condition=%s\n' "$write_condition"; done
    printf 'notify=%s\n' "$write_notify"
  } > "$write_tmp" || { rm -f "$write_tmp"; return 1; }
  chmod 0600 "$write_tmp" && mv -f "$write_tmp" "$(rule_file "$write_id")" || {
    rm -f "$write_tmp"
    return 1
  }
  printf '%s\n' "$write_id"
}

list_rules() {
  for file in "$RULE_DIR"/*.conf; do
    [ -f "$file" ] || continue
    parse_rule "$file" || continue
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
      "$parsed_order" "$parsed_id" "$parsed_name" "$parsed_action" "$parsed_enabled" "$parsed_mode" "$parsed_conditions" "$parsed_notify"
  done | sort -t "$(printf '\t')" -k1,1n -k2,2 | cut -f2-
}

delete_rule() {
  delete_file="$(rule_file "$1")" || return 2
  [ -f "$delete_file" ] || return 1
  rm -f "$delete_file" "$NB_RUN_DIR/automation.screen.$1" "$NB_RUN_DIR/automation.range.$1"
}

valid_journal_key() {
  journal_key_value="${1:-}"
  case "$journal_key_value" in *:*) journal_key_rule="${journal_key_value%%:*}"; journal_key_time="${journal_key_value#*:}" ;; *) return 1 ;; esac
  valid_id "$journal_key_rule" || return 1
  case "$journal_key_time" in ????-??-??T??:??) ;; *) return 1 ;; esac
  case "$journal_key_time" in *[!0-9T:-]*) return 1 ;; esac
  case "${journal_key_time#*T}" in [01][0-9]:[0-5][0-9]|2[0-3]:[0-5][0-9]) return 0 ;; esac
  return 1
}

valid_journal_line() {
  set -f
  set -- $1
  [ "$#" -eq 6 ] || { set +f; return 1; }
  set +f
  [ "$1" = v=1 ] || return 1
  case "$2" in
    ts=????-??-??T??:??:??+[0-9][0-9]:[0-9][0-9]|ts=????-??-??T??:??:??-[0-9][0-9]:[0-9][0-9]) ;;
    *) return 1 ;;
  esac
  journal_timestamp="${2#ts=}"
  case "$journal_timestamp" in *[!0-9T:+-]*) return 1 ;; esac
  case "$3" in rule=auto-[a-f0-9][a-f0-9][a-f0-9][a-f0-9][a-f0-9][a-f0-9][a-f0-9][a-f0-9]) ;; *) return 1 ;; esac
  case "$4" in action=connect|action=disconnect|action=notify) ;; *) return 1 ;; esac
  case "$5" in event=started|event=success|event=skipped|event=failed|event=conflict) ;; *) return 1 ;; esac
  case "$6" in key=*) valid_journal_key "${6#key=}" || return 1 ;; *) return 1 ;; esac
  journal_line_rule="${3#rule=}"
  journal_line_key="${6#key=}"
  [ "$journal_line_rule" = "${journal_line_key%%:*}" ] || return 1
  return 0
}

journal_event() {
  journal_rule="$1"
  journal_action_name="$2"
  journal_event_name="$3"
  journal_key="$4"
  valid_id "$journal_rule" && valid_action "$journal_action_name" || return 1
  case "$journal_event_name" in started|success|skipped|failed|conflict) ;; *) return 1 ;; esac
  valid_journal_key "$journal_key" || return 1
  journal_rotate || return 1
  printf 'v=1 ts=%s rule=%s action=%s event=%s key=%s\n' \
    "$(date '+%Y-%m-%dT%H:%M:%S%z' | sed 's/\([+-][0-9][0-9]\)\([0-9][0-9]\)$/\1:\2/')" "$journal_rule" "$journal_action_name" \
    "$journal_event_name" "$journal_key" >> "$JOURNAL"
}

journal_rotate() {
  [ -f "$JOURNAL" ] || return 0
  journal_size="$(wc -c < "$JOURNAL" | tr -d ' ')"
  case "$journal_size" in ''|*[!0-9]*) return 0 ;; esac
  [ "$journal_size" -ge 262144 ] || return 0
  journal_today="$(date '+%Y-%m-%d')"
  checkpoint_raw="$NB_RUN_DIR/automation.checkpoint.raw.$$"
  checkpoint_tmp="$NB_RUN_DIR/automation.checkpoint.$$"
  : > "$checkpoint_raw" || return 1
  for checkpoint_source in "$NB_RUN_DIR/automation.checkpoint" "$JOURNAL"; do
    [ -f "$checkpoint_source" ] || continue
    while IFS= read -r checkpoint_line || [ -n "$checkpoint_line" ]; do
      case "$checkpoint_line" in
        key=*) checkpoint_key="${checkpoint_line#key=}" ;;
        *) valid_journal_line "$checkpoint_line" || continue; checkpoint_key="${checkpoint_line##* key=}" ;;
      esac
      valid_journal_key "$checkpoint_key" || continue
      case "$checkpoint_key" in *:"$journal_today"T*) printf 'key=%s\n' "$checkpoint_key" >> "$checkpoint_raw" ;; esac
    done < "$checkpoint_source"
  done
  sort -u "$checkpoint_raw" > "$checkpoint_tmp" || {
    rm -f "$checkpoint_raw" "$checkpoint_tmp"
    return 1
  }
  rm -f "$checkpoint_raw"
  chmod 0600 "$checkpoint_tmp" && mv -f "$checkpoint_tmp" "$NB_RUN_DIR/automation.checkpoint" || {
    rm -f "$checkpoint_tmp"
    return 1
  }
  mv -f "$JOURNAL" "$JOURNAL.1" || return 1
}

journal_has_key() {
  journal_wanted="$1"
  for checkpoint_source in "$NB_RUN_DIR/automation.checkpoint" "$JOURNAL" "$JOURNAL.1"; do
    [ -f "$checkpoint_source" ] || continue
    while IFS= read -r journal_line || [ -n "$journal_line" ]; do
      case "$checkpoint_source:$journal_line" in
        *automation.checkpoint:key=*)
          [ "${journal_line#key=}" = "$journal_wanted" ] && valid_journal_key "${journal_line#key=}" && return 0
          ;;
        *)
          valid_journal_line "$journal_line" || continue
          journal_key_field="${journal_line##* key=}"
          [ "$journal_key_field" = "$journal_wanted" ] && return 0
          ;;
      esac
    done < "$checkpoint_source"
  done
  return 1
}

journal_has_event() {
  journal_wanted_key="$1"
  journal_wanted_event="$2"
  for journal_source in "$NB_RUN_DIR/automation.checkpoint" "$JOURNAL" "$JOURNAL.1"; do
    [ -f "$journal_source" ] || continue
    while IFS= read -r journal_line || [ -n "$journal_line" ]; do
      valid_journal_line "$journal_line" || continue
      case "$journal_line" in *" event=$journal_wanted_event key=$journal_wanted_key") return 0 ;; esac
    done < "$journal_source"
  done
  return 1
}

journal_list() {
  [ -f "$JOURNAL" ] || [ -f "$JOURNAL.1" ] || return 0
  for journal_source in "$JOURNAL.1" "$JOURNAL"; do
    [ -f "$journal_source" ] || continue
    while IFS= read -r journal_line || [ -n "$journal_line" ]; do
      valid_journal_line "$journal_line" && printf '%s\n' "$journal_line"
    done < "$journal_source"
  done
}

schedule_occurrence() {
  occurrence_schedule="$1"
  occurrence_tolerance="${2:-300}"
  now_epoch="$(date '+%s')"
  now_date="$(date '+%Y-%m-%d')"
  now_day="$(date '+%u')"
  case "$occurrence_schedule" in
    once:*)
      occurrence="${occurrence_schedule#once:}"
      occurrence_date="${occurrence%T*}"
      occurrence_time="${occurrence#*T}"
      ;;
    daily:*) occurrence_date="$now_date"; occurrence_time="${occurrence_schedule#daily:}" ;;
    weekdays:*)
      [ "$now_day" -le 5 ] || return 1
      occurrence_date="$now_date"
      occurrence_time="${occurrence_schedule#weekdays:}"
      ;;
    weekly:*)
      occurrence_day="${occurrence_schedule#weekly:}"
      occurrence_day="${occurrence_day%%@*}"
      [ "$now_day" = "$occurrence_day" ] || return 1
      occurrence_date="$now_date"
      occurrence_time="${occurrence_schedule##*@}"
      ;;
    *) return 1 ;;
  esac
  occurrence_epoch="$(date -d "$occurrence_date $occurrence_time" '+%s' 2>/dev/null || true)"
  case "$occurrence_epoch" in ''|*[!0-9]*) return 1 ;; esac
  delta=$((now_epoch - occurrence_epoch))
  [ "$delta" -ge 0 ] && [ "$delta" -le "$occurrence_tolerance" ] || return 1
  printf '%sT%s\n' "$occurrence_date" "$occurrence_time"
}

automation_daemon_running() {
  if command -v busybox >/dev/null 2>&1; then
    busybox pgrep -f "$NB_DAEMON_CMD" >/dev/null 2>&1
  else
    ps -A -o PID,ARGS 2>/dev/null | awk '/netbird service run/ && $0 !~ /awk/ { found = 1 } END { exit !found }'
  fi
}

automation_status_json() {
  if command -v busybox >/dev/null 2>&1; then
    busybox timeout 10 netbird --daemon-addr "$NB_DAEMON_ADDR" status --json 2>/dev/null
  else
    netbird --daemon-addr "$NB_DAEMON_ADDR" status --json 2>/dev/null
  fi
}

notify_action() {
  notify_rule_id="$1"
  notify_rule_name="$2"
  command -v cmd >/dev/null 2>&1 || return 1
  notify_message="NetBird 自动化：$notify_rule_name"
  # Same shell-uid and detached-stdin requirements as notify_rule_result.
  if command -v busybox >/dev/null 2>&1; then
    busybox setuidgid 2000 cmd notification post -S bigtext -t "NetBird 自动化" "netbird-automation-$notify_rule_id" "$notify_message" </dev/null >/dev/null 2>&1 && return 0
  fi
  cmd notification post -S bigtext -t "NetBird 自动化" "netbird-automation-$notify_rule_id" "$notify_message" </dev/null >/dev/null 2>&1
}

notify_rule_result() {
  notify_enabled="$1"
  notify_rule_id="$2"
  notify_rule_name="$3"
  notify_event_name="$4"
  [ "$notify_enabled" = 1 ] || return 0
  command -v cmd >/dev/null 2>&1 || return 0
  case "$notify_event_name" in
    success) notify_result="成功" ;;
    skipped) notify_result="已跳过" ;;
    failed) notify_result="失败" ;;
    conflict) notify_result="冲突" ;;
    *) return 0 ;;
  esac
  notify_message="NetBird 自动化：$notify_rule_name - $notify_result"
  # Root (uid 0) notifications are silently dropped on recent Android builds,
  # so post as the shell uid (2000); detach stdin because rule evaluation
  # runs with stdin redirected from the rule list.
  if command -v busybox >/dev/null 2>&1; then
    busybox setuidgid 2000 cmd notification post -S bigtext -t "NetBird 自动化" "netbird-automation-$notify_rule_id" "$notify_message" </dev/null >/dev/null 2>&1 && return 0
  fi
  cmd notification post -S bigtext -t "NetBird 自动化" "netbird-automation-$notify_rule_id" "$notify_message" </dev/null >/dev/null 2>&1 || true
}

execute_rule() {
  execute_id="$1"
  execute_name="$2"
  execute_action="$3"
  execute_notify="$4"
  execute_key="$5"
  execute_service="$NB_SCRIPTS_DIR/netbird.service"
  if [ "$execute_action" = notify ]; then
    journal_event "$execute_id" "$execute_action" started "$execute_key" || return 1
    if notify_action "$execute_id" "$execute_name"; then
      journal_event "$execute_id" "$execute_action" success "$execute_key"
      return 0
    fi
    journal_event "$execute_id" "$execute_action" failed "$execute_key"
    return 1
  fi
  if automation_daemon_running; then
    execute_status="$(automation_status_json || true)"
  else
    execute_status=""
  fi
  case "$execute_action:$execute_status" in
    connect:*'"daemonStatus":"Connected"'*)
      # Already in the desired state: record skipped for the journal, but do
      # not send a system notification for no-op executions.
      journal_event "$execute_id" "$execute_action" skipped "$execute_key"
      return 0
      ;;
    disconnect:*'"daemonStatus":"Disconnected"'*)
      journal_event "$execute_id" "$execute_action" skipped "$execute_key"
      return 0
      ;;
  esac
  if [ "$execute_action" = disconnect ] && ! automation_daemon_running; then
    journal_event "$execute_id" "$execute_action" skipped "$execute_key"
    return 0
  fi
  journal_event "$execute_id" "$execute_action" started "$execute_key" || return 1
  execute_command=up
  [ "$execute_action" = connect ] || execute_command=down
  "$execute_service" "$execute_command" >/dev/null 2>&1
  execute_rc="$?"
  if [ "$execute_rc" -eq 0 ]; then
    journal_event "$execute_id" "$execute_action" success "$execute_key"
    notify_rule_result "$execute_notify" "$execute_id" "$execute_name" success
  else
    journal_event "$execute_id" "$execute_action" failed "$execute_key"
    notify_rule_result "$execute_notify" "$execute_id" "$execute_name" failed
  fi
  return "$execute_rc"
}

peer_status_field() {
  printf '%s\n' "$1" | grep -o "\"$2\":\"[^\"]*\"" | head -n 1 | cut -d'"' -f4
}

# One "fqdn<TAB>status<TAB>connectionType" line per peer from status --json.
peer_status_rows() {
  printf '%s\n' "$1" | sed 's/{"fqdn"/\
{"fqdn"/g' | while IFS= read -r peer_status_obj; do
    case "$peer_status_obj" in *'"fqdn"'*) ;; *) continue ;; esac
    peer_status_fqdn="$(peer_status_field "$peer_status_obj" fqdn)"
    valid_peer_fqdn "$peer_status_fqdn" || continue
    peer_status_state="$(peer_status_field "$peer_status_obj" status)"
    peer_status_type="$(peer_status_field "$peer_status_obj" connectionType)"
    case "$peer_status_state" in Connected|Disconnected|Connecting) ;; *) peer_status_state="Unknown" ;; esac
    case "$peer_status_type" in P2P|Relayed) ;; *) peer_status_type="-" ;; esac
    printf '%s\t%s\t%s\n' "$peer_status_fqdn" "$peer_status_state" "$peer_status_type"
  done
}

# Emit event-condition tokens for transitions between two peer snapshots.
peer_transitions() {
  awk -F '\t' '
    FILENAME == ARGV[1] {
      if ($1 != "") { pst[$1] = $2; pty[$1] = $3; seen[$1] = 1 }
      next
    }
    $1 != "" {
      seen[$1] = 1
      if ($2 == "Connected" && pst[$1] != "Connected") print "peer-online:" $1
      if (pst[$1] == "Connected" && $2 != "Connected") print "peer-offline:" $1
      if ($2 == "Connected" && pst[$1] == "Connected" && pty[$1] != $3 && ($3 == "P2P" || $3 == "Relayed")) print "peer-type:" $1 ":" $3
      cur[$1] = 1
    }
    END {
      for (f in seen) if (!(f in cur) && pst[f] == "Connected") print "peer-offline:" f
    }
  ' "$1" "$2"
}

# Screen state detection: dumpsys output is captured in full before parsing so
# awk can stop early without causing Broken pipe stderr on live dumpsys writes.
# Field names vary (mWakefulness vs getWakefulnessLocked()) and some dumps contain
# numeric mWakefulness=1 lines, so only known string values match.
screen_state_from_power() {
  awk '
    {
      line = $0
      gsub(/\r/, "", line)
      if (index(line, "=") == 0) next
      key = line
      val = line
      sub(/=.*/, "", key)
      sub(/^[^=]*=/, "", val)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", key)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", val)
      if (tolower(key) !~ /wakefulness/) next
      val = tolower(val)
      if (val == "awake" || val == "dreaming") { print "on"; found = 1; exit }
      if (val == "asleep" || val == "dozing") { print "off"; found = 1; exit }
    }
    END { if (!found) exit 1 }
  '
}

screen_state_from_window() {
  awk '
    {
      line = tolower($0)
      gsub(/\r/, "", line)
      if (line ~ /screenstate[[:space:]]*=[[:space:]]*screen_state_on/) { print "on"; found = 1; exit }
      if (line ~ /screenstate[[:space:]]*=[[:space:]]*screen_state_off/) { print "off"; found = 1; exit }
      if (line ~ /interactivestate[[:space:]]*=[[:space:]]*interactive_state_awake/) { if (win_int == "") win_int = "on" }
      if (line ~ /interactivestate[[:space:]]*=[[:space:]]*interactive_state_sleep/) { if (win_int == "") win_int = "off" }
    }
    END { if (!found && win_int != "") { print win_int; found = 1 } if (!found) exit 1 }
  '
}

screen_state_from_idle() {
  awk '
    {
      line = $0
      gsub(/\r/, "", line)
      if (line ~ /^[[:space:]]*mScreenOn[[:space:]]*=[[:space:]]*true([[:space:]]|$)/) { print "on"; found = 1; exit }
      if (line ~ /^[[:space:]]*mScreenOn[[:space:]]*=[[:space:]]*false([[:space:]]|$)/) { print "off"; found = 1; exit }
    }
    END { if (!found) exit 1 }
  '
}

dumpsys_read() {
  if command -v busybox >/dev/null 2>&1; then
    busybox timeout 10 dumpsys "$@" 2>/dev/null || true
  else
    dumpsys "$@" 2>/dev/null || true
  fi
}

read_screen_state() {
  if ! command -v dumpsys >/dev/null 2>&1; then
    printf 'unknown\n'
    return 0
  fi
  ss_dump_out="$(dumpsys_read power)"
  ss_dump_state="$(printf '%s\n' "$ss_dump_out" | screen_state_from_power || true)"
  case "$ss_dump_state" in on|off) printf '%s\n' "$ss_dump_state"; return 0 ;; esac

  ss_dump_out="$(dumpsys_read window policy)"
  ss_dump_state="$(printf '%s\n' "$ss_dump_out" | screen_state_from_window || true)"
  case "$ss_dump_state" in on|off) printf '%s\n' "$ss_dump_state"; return 0 ;; esac

  ss_dump_out="$(dumpsys_read deviceidle)"
  ss_dump_state="$(printf '%s\n' "$ss_dump_out" | screen_state_from_idle || true)"
  case "$ss_dump_state" in on|off) ;; *) ss_dump_state="unknown" ;; esac
  printf '%s\n' "$ss_dump_state"
}

# Battery/power state: Linux power_supply sysfs is the primary source (a couple
# of tiny file reads, no process spawn); dumpsys battery is only a fallback for
# the rare device whose sysfs layout is unreadable/non-standard. This function
# sets battery_level (0..100 or empty) and battery_power (charging|battery or
# empty for unknown) and never calls dumpsys when sysfs gives usable data.
read_battery_state() {
  battery_level=""
  battery_power=""
  bb_root="${NB_POWER_SUPPLY_DIR:-/sys/class/power_supply}"
  bb_battery_dir=""
  bb_fallback_dir=""
  for bb_candidate in "$bb_root"/*; do
    [ -d "$bb_candidate" ] || continue
    if [ "${bb_candidate##*/}" = battery ] &&
      { [ -r "$bb_candidate/capacity" ] || [ -r "$bb_candidate/status" ]; }; then
      bb_battery_dir="$bb_candidate"
      break
    fi
    if [ -z "$bb_fallback_dir" ] && [ -r "$bb_candidate/capacity" ] && [ -r "$bb_candidate/status" ]; then
      bb_fallback_dir="$bb_candidate"
    fi
  done
  [ -n "$bb_battery_dir" ] || bb_battery_dir="$bb_fallback_dir"

  bb_capacity=""
  bb_status=""
  if [ -n "$bb_battery_dir" ]; then
    if [ -r "$bb_battery_dir/capacity" ]; then
      IFS= read -r bb_capacity < "$bb_battery_dir/capacity" || true
    fi
    if [ -r "$bb_battery_dir/status" ]; then
      IFS= read -r bb_status < "$bb_battery_dir/status" || true
    fi
  fi
  case "$bb_capacity" in 0|100|[1-9]|[1-9][0-9]) battery_level="$bb_capacity" ;; esac

  bb_status_state=""
  case "$bb_status" in
    Charging|Full|"Not charging") bb_status_state=charging ;;
    Discharging) bb_status_state=battery ;;
  esac
  bb_charger_seen=0
  bb_external=0
  for bb_candidate in "$bb_root"/*; do
    [ -d "$bb_candidate" ] || continue
    [ "$bb_candidate" = "$bb_battery_dir" ] && continue
    [ -r "$bb_candidate/online" ] || continue
    bb_online=""
    IFS= read -r bb_online < "$bb_candidate/online" || true
    case "$bb_online" in
      0|1)
        bb_charger_seen=1
        [ "$bb_online" = 1 ] && bb_external=1
        ;;
    esac
  done
  if [ "$bb_external" = 1 ]; then
    battery_power=charging
  elif [ -n "$bb_status_state" ]; then
    battery_power="$bb_status_state"
  elif [ "$bb_charger_seen" = 1 ]; then
    battery_power=battery
  fi
  return 0
}

read_battery_state_fallback() {
  command -v dumpsys >/dev/null 2>&1 || return 0
  bb_dump="$(dumpsys_read battery)"
  [ -n "$bb_dump" ] || return 0
  bb_powered_seen=0
  bb_powered=0
  bb_status_state=""
  while IFS= read -r bb_line || [ -n "$bb_line" ]; do
    bb_trim="${bb_line#"${bb_line%%[![:space:]]*}"}"
    case "$bb_trim" in
      level:*)
        bb_val="${bb_trim#level:}"
        bb_val="${bb_val#"${bb_val%%[![:space:]]*}"}"
        bb_val="${bb_val%"${bb_val##*[![:space:]]}"}"
        case "$bb_val" in 0|100|[1-9]|[1-9][0-9]) battery_level="$bb_val" ;; esac
        ;;
      status:*)
        bb_val="${bb_trim#status:}"
        bb_val="${bb_val#"${bb_val%%[![:space:]]*}"}"
        case "$bb_val" in
          2|4|5) bb_status_state=charging ;;
          3) bb_status_state=battery ;;
        esac
        ;;
      "AC powered:"*|"USB powered:"*|"Wireless powered:"*)
        bb_val="${bb_trim#*:}"
        bb_val="${bb_val#"${bb_val%%[![:space:]]*}"}"
        bb_val="${bb_val%"${bb_val##*[![:space:]]}"}"
        bb_powered_seen=1
        case "$bb_val" in true|TRUE|True) bb_powered=1 ;; esac
        ;;
    esac
  done <<EOF
$bb_dump
EOF
  if [ "$bb_powered" = 1 ]; then
    battery_power=charging
  elif [ -n "$bb_status_state" ]; then
    battery_power="$bb_status_state"
  elif [ "$bb_powered_seen" = 1 ]; then
    battery_power=battery
  fi
}

read_battery_state_complete() {
  read_battery_state
  if [ -z "$battery_level" ] && [ -z "$battery_power" ]; then
    read_battery_state_fallback
  fi
}

screen_boot_id() {
  ss_boot="$(cat /proc/sys/kernel/random/boot_id 2>/dev/null || true)"
  [ -n "$ss_boot" ] || ss_boot="unknown"
  printf '%s\n' "$ss_boot"
}

# Poll gap beyond this resets screen timers: screen time only accumulates while
# a rule that needs it is actively being evaluated (e.g. inside its time window).
SCREEN_POLL_MAX_GAP=90
BATTERY_POLL_MAX_GAP=90
PEER_POLL_MAX_GAP=90

next_eval_cycle() {
  cycle_file="$NB_RUN_DIR/automation.cycle"
  cycle_value="$(cat "$cycle_file" 2>/dev/null || true)"
  case "$cycle_value" in ''|*[!0-9]*) cycle_value=0 ;; esac
  cycle_value=$((cycle_value + 1))
  printf '%s\n' "$cycle_value" > "$cycle_file"
  eval_cycle="$cycle_value"
}

# Maintain global screen state across polls and emit state-entry edge tokens
# (screen-on / screen-off). Duration thresholds are tracked per rule so time
# outside a rule's window never accumulates.
update_screen_snapshot() {
  ss_now_epoch="$(date '+%s')"
  screen_now_epoch="$ss_now_epoch"
  ss_boot_id="$(screen_boot_id)"
  screen_now_state="$(read_screen_state)"

  ss_file="$NB_RUN_DIR/automation.screen"
  ss_saved_boot=""
  ss_saved_state=""
  ss_saved_since=""
  ss_saved_elapsed=""
  ss_saved_checked=""
  ss_saved_cycle=""
  if [ -f "$ss_file" ]; then
    while IFS='=' read -r ss_key ss_val; do
      case "$ss_key" in
        boot_id) ss_saved_boot="$ss_val" ;;
        state) ss_saved_state="$ss_val" ;;
        since) ss_saved_since="$ss_val" ;;
        elapsed) ss_saved_elapsed="$ss_val" ;;
        checked) ss_saved_checked="$ss_val" ;;
        cycle) ss_saved_cycle="$ss_val" ;;
      esac
    done < "$ss_file"
  fi

  ss_saved_ok=1
  [ "$ss_saved_boot" = "$ss_boot_id" ] || ss_saved_ok=0
  case "$ss_saved_state" in on|off) ;; *) ss_saved_ok=0 ;; esac
  case "$ss_saved_since" in ''|*[!0-9]*) ss_saved_ok=0 ;; esac
  case "$ss_saved_elapsed" in ''|*[!0-9]*) ss_saved_ok=0 ;; esac
  case "$ss_saved_checked" in ''|*[!0-9]*) ss_saved_ok=0 ;; esac
  case "$ss_saved_cycle" in ''|*[!0-9]*) ss_saved_ok=0 ;; esac
  ss_gap=0
  if [ "$ss_saved_ok" = 1 ]; then
    [ "$ss_saved_cycle" = "$((eval_cycle - 1))" ] || ss_gap=1
    ss_since_check=$((ss_now_epoch - ss_saved_checked))
    if [ "$ss_since_check" -lt 0 ] || [ "$ss_since_check" -gt "$SCREEN_POLL_MAX_GAP" ]; then
      ss_gap=1
    fi
  fi

  ss_write_state=""
  ss_write_since=""
  ss_write_elapsed=""

  if [ "$screen_now_state" = on ] || [ "$screen_now_state" = off ]; then
    if [ "$ss_saved_ok" = 0 ] || [ "$ss_gap" = 1 ]; then
      # First observation, reboot or a gap since the last poll: start fresh.
      ss_since="$ss_now_epoch"
      ss_elapsed=0
      ss_next_elapsed=0
    elif [ "$ss_saved_state" != "$screen_now_state" ]; then
      ss_since="$ss_now_epoch"
      ss_elapsed=0
      ss_next_elapsed=0
      printf 'screen-%s\n' "$screen_now_state" >> "$transition_file"
    else
      ss_since="$ss_saved_since"
      ss_elapsed=$((ss_now_epoch - ss_since))
      ss_next_elapsed="$ss_elapsed"
      if [ "$ss_elapsed" -lt 0 ] || [ "$ss_elapsed" -lt "$ss_saved_elapsed" ]; then
        # Wall clock stepped backwards; re-anchor cleanly.
        ss_since="$ss_now_epoch"
        ss_elapsed=0
        ss_next_elapsed=0
      fi
    fi
    ss_write_state="$screen_now_state"
    ss_write_since="$ss_since"
    ss_write_elapsed="$ss_next_elapsed"
  elif [ "$ss_saved_ok" = 1 ] && [ "$ss_gap" = 0 ]; then
    ss_write_state="$ss_saved_state"
    ss_write_since="$ss_saved_since"
    ss_write_elapsed="$ss_saved_elapsed"
  fi

  if [ -n "$ss_write_state" ]; then
    ss_state_tmp="$NB_RUN_DIR/automation.screen.$$"
    {
      printf 'boot_id=%s\nstate=%s\nsince=%s\nelapsed=%s\nchecked=%s\ncycle=%s\n' \
        "$ss_boot_id" "$ss_write_state" "$ss_write_since" "$ss_write_elapsed" "$ss_now_epoch" "$eval_cycle"
    } > "$ss_state_tmp" && {
      chmod 0600 "$ss_state_tmp" 2>/dev/null || true
      mv -f "$ss_state_tmp" "$ss_file" 2>/dev/null || true
    }
  fi
}

# Per-rule duration timer: only called for rules whose time gate passed and
# that still need screen evaluation, so time outside the window never counts.
# Emits rule-scoped level/duration tokens to avoid cross-rule leakage.
update_rule_screen_timer() {
  urs_id="$1"
  urs_conditions="$2"
  urs_now_state="$3"
  urs_now_epoch="$4"
  urs_file="$NB_RUN_DIR/automation.screen.$urs_id"
  urs_boot_id="$(screen_boot_id)"
  urs_saved_boot=""
  urs_saved_state=""
  urs_saved_since=""
  urs_saved_elapsed=""
  urs_saved_checked=""
  urs_saved_cycle=""
  if [ -f "$urs_file" ]; then
    while IFS='=' read -r urs_key urs_val; do
      case "$urs_key" in
        boot_id) urs_saved_boot="$urs_val" ;;
        state) urs_saved_state="$urs_val" ;;
        since) urs_saved_since="$urs_val" ;;
        elapsed) urs_saved_elapsed="$urs_val" ;;
        checked) urs_saved_checked="$urs_val" ;;
        cycle) urs_saved_cycle="$urs_val" ;;
      esac
    done < "$urs_file"
  fi

  urs_saved_ok=1
  [ "$urs_saved_boot" = "$urs_boot_id" ] || urs_saved_ok=0
  case "$urs_saved_state" in on|off) ;; *) urs_saved_ok=0 ;; esac
  case "$urs_saved_since" in ''|*[!0-9]*) urs_saved_ok=0 ;; esac
  case "$urs_saved_elapsed" in ''|*[!0-9]*) urs_saved_ok=0 ;; esac
  case "$urs_saved_checked" in ''|*[!0-9]*) urs_saved_ok=0 ;; esac
  case "$urs_saved_cycle" in ''|*[!0-9]*) urs_saved_ok=0 ;; esac

  if [ "$urs_now_state" != on ] && [ "$urs_now_state" != off ]; then
    # Unknown reads preserve accumulated time and refresh liveness as long as
    # this rule was evaluated on the immediately previous cycle.
    if [ "$urs_saved_ok" = 1 ] && [ "$urs_saved_cycle" = "$((eval_cycle - 1))" ]; then
      urs_tmp="$urs_file.$$"
      {
        printf 'boot_id=%s\nstate=%s\nsince=%s\nelapsed=%s\nchecked=%s\ncycle=%s\n' \
          "$urs_boot_id" "$urs_saved_state" "$urs_saved_since" "$urs_saved_elapsed" "$urs_now_epoch" "$eval_cycle"
      } > "$urs_tmp" && {
        chmod 0600 "$urs_tmp" 2>/dev/null || true
        mv -f "$urs_tmp" "$urs_file" 2>/dev/null || true
      }
    fi
    return 0
  fi

  urs_gap=0
  if [ "$urs_saved_ok" = 1 ]; then
    [ "$urs_saved_cycle" = "$((eval_cycle - 1))" ] || urs_gap=1
    urs_since_check=$((urs_now_epoch - urs_saved_checked))
    if [ "$urs_since_check" -lt 0 ] || [ "$urs_since_check" -gt "$SCREEN_POLL_MAX_GAP" ]; then
      urs_gap=1
    fi
  fi

  if [ "$urs_saved_ok" = 0 ] || [ "$urs_gap" = 1 ]; then
    urs_since="$urs_now_epoch"
    urs_elapsed=0
    urs_prev=0
  elif [ "$urs_saved_state" != "$urs_now_state" ]; then
    urs_since="$urs_now_epoch"
    urs_elapsed=0
    urs_prev=-1
  else
    urs_since="$urs_saved_since"
    urs_elapsed=$((urs_now_epoch - urs_since))
    if [ "$urs_elapsed" -lt 0 ] || [ "$urs_elapsed" -lt "$urs_saved_elapsed" ]; then
      urs_since="$urs_now_epoch"
      urs_elapsed=0
      urs_prev=0
    else
      urs_prev="$urs_saved_elapsed"
    fi
  fi

  for urs_cond in $(printf '%s' "$urs_conditions" | tr ',' ' '); do
    case "$urs_cond" in
      screen-on:*|screen-off:*)
        urs_want="${urs_cond#screen-}"
        urs_want="${urs_want%%:*}"
        urs_threshold="${urs_cond#*:}"
        if [ "$urs_want" = "$urs_now_state" ] && [ "$urs_elapsed" -ge "$urs_threshold" ]; then
          urs_level_token="screen-level:$urs_id:$urs_cond"
          grep -Fxq -- "$urs_level_token" "$transition_file" || printf '%s\n' "$urs_level_token" >> "$transition_file"
          if [ "$urs_prev" -lt "$urs_threshold" ] && [ "$urs_threshold" -le "$urs_elapsed" ]; then
            urs_event_token="screen-duration:$urs_id:$urs_cond"
            grep -Fxq -- "$urs_event_token" "$transition_file" || printf '%s\n' "$urs_event_token" >> "$transition_file"
          fi
        fi
        ;;
    esac
  done

  urs_tmp="$urs_file.$$"
  {
    printf 'boot_id=%s\nstate=%s\nsince=%s\nelapsed=%s\nchecked=%s\ncycle=%s\n' \
      "$urs_boot_id" "$urs_now_state" "$urs_since" "$urs_elapsed" "$urs_now_epoch" "$eval_cycle"
  } > "$urs_tmp" && {
    chmod 0600 "$urs_tmp" 2>/dev/null || true
    mv -f "$urs_tmp" "$urs_file" 2>/dev/null || true
  }
}

range_matches_now() {
  rm_body="${1#range:}"
  awk -v range="$rm_body" -v now="$2" 'BEGIN {
    split(range, parts, "-")
    split(parts[1], s, ":")
    split(parts[2], e, ":")
    split(now, n, ":")
    sm = s[1] * 60 + s[2]
    em = e[1] * 60 + e[2]
    nm = n[1] * 60 + n[2]
    if (sm < em) ok = (nm >= sm && nm < em)
    else ok = (nm >= sm || nm < em)
    exit ok ? 0 : 1
  }'
}

# Per-rule range state: emit a one-shot entry token when a range becomes active
# for that rule (including newly enabled/created rules and after reboot/gaps).
update_rule_range_state() {
  urr_id="$1"
  urr_conditions="$2"
  urr_now="$3"
  urr_file="$NB_RUN_DIR/automation.range.$urr_id"
  urr_boot_id="$(screen_boot_id)"
  urr_saved_boot=""
  urr_saved_cycle=""
  urr_saved_active=""
  if [ -f "$urr_file" ]; then
    while IFS='=' read -r urr_key urr_val; do
      case "$urr_key" in
        boot_id) urr_saved_boot="$urr_val" ;;
        cycle) urr_saved_cycle="$urr_val" ;;
        active) urr_saved_active="$urr_val" ;;
      esac
    done < "$urr_file"
  fi
  urr_prev_active=""
  if [ -f "$urr_file" ] && [ "$urr_saved_boot" = "$urr_boot_id" ] && [ "$urr_saved_cycle" = "$((eval_cycle - 1))" ]; then
    urr_prev_active="$urr_saved_active"
  fi
  urr_cur_active=""
  for urr_cond in $(printf '%s' "$urr_conditions" | tr ',' ' '); do
    case "$urr_cond" in
      range:*)
        if range_matches_now "$urr_cond" "$urr_now"; then
          urr_cur_active="${urr_cur_active}${urr_cur_active:+,}$urr_cond"
          case ",$urr_prev_active," in
            *",$urr_cond,"*) ;;
            *) printf 'range-entry:%s:%s\n' "$urr_id" "$urr_cond" >> "$transition_file" ;;
          esac
        fi
        ;;
    esac
  done
  urr_tmp="$urr_file.$$"
  {
    printf 'boot_id=%s\ncycle=%s\nactive=%s\n' "$urr_boot_id" "$eval_cycle" "$urr_cur_active"
  } > "$urr_tmp" && {
    chmod 0600 "$urr_tmp" 2>/dev/null || true
    mv -f "$urr_tmp" "$urr_file" 2>/dev/null || true
  }
}


battery_condition_matches() {
  case "$1" in
    battery\<=*) [ -n "$battery_now_level" ] && [ "$battery_now_level" -le "${1#battery<=}" ] ;;
    battery\>=*) [ -n "$battery_now_level" ] && [ "$battery_now_level" -ge "${1#battery>=}" ] ;;
    power:charging) [ "$battery_now_power" = charging ] ;;
    power:battery) [ "$battery_now_power" = battery ] ;;
    *) return 1 ;;
  esac
}

battery_condition_entered() {
  case "$1" in
    battery\<=*)
      bce_threshold="${1#battery<=}"
      [ -n "$battery_prev_level" ] && [ -n "$battery_now_level" ] &&
        [ "$battery_prev_level" -gt "$bce_threshold" ] && [ "$battery_now_level" -le "$bce_threshold" ]
      ;;
    battery\>=*)
      bce_threshold="${1#battery>=}"
      [ -n "$battery_prev_level" ] && [ -n "$battery_now_level" ] &&
        [ "$battery_prev_level" -lt "$bce_threshold" ] && [ "$battery_now_level" -ge "$bce_threshold" ]
      ;;
    power:charging|power:battery)
      [ -n "$battery_prev_power" ] && [ -n "$battery_now_power" ] &&
        [ "$battery_prev_power" != "${1#power:}" ] && [ "$battery_now_power" = "${1#power:}" ]
      ;;
    *) return 1 ;;
  esac
}

# `all` requires every condition to match the current evaluation and time
# conditions to resolve to the same planned minute; `any` evaluates each due
# planned minute or peer event independently. Notify actions never conflict
# with connect/disconnect in the same minute.
evaluate_occurrence() {
  evaluate_id="$1"
  evaluate_name="$2"
  evaluate_action="$3"
  evaluate_notify="$4"
  evaluate_key="$evaluate_id:$5"
  conflict_action=""
  while IFS="$(printf '\t')" read -r occurrence_minute occurrence_action; do
    [ "$occurrence_minute" = "$5" ] || continue
    if [ "$occurrence_action" != "$evaluate_action" ] &&
      [ "$occurrence_action" != notify ] && [ "$evaluate_action" != notify ]; then
      conflict_action="$occurrence_action"
      break
    fi
  done < "$occurrence_actions"
  if [ -n "$conflict_action" ]; then
    if ! journal_has_event "$evaluate_key" conflict; then
      journal_event "$evaluate_id" "$evaluate_action" conflict "$evaluate_key"
      notify_rule_result "$evaluate_notify" "$evaluate_id" "$evaluate_name" conflict
    fi
    return 0
  fi
  printf '%s\t%s\n' "$5" "$evaluate_action" >> "$occurrence_actions"
  journal_has_key "$evaluate_key" && return 0
  execute_rule "$evaluate_id" "$evaluate_name" "$evaluate_action" "$evaluate_notify" "$evaluate_key" || true
}

# Lazy providers: each lower-priority source is queried at most once per
# evaluation and only if a rule still needs it after higher-priority checks.
ensure_screen_queried() {
  [ "$screen_query_done" = 1 ] && return 0
  screen_query_done=1
  update_screen_snapshot
}

ensure_battery_queried() {
  [ "$battery_query_done" = 1 ] && return 0
  battery_query_done=1
  battery_now_epoch="$(date '+%s')"
  battery_boot_id="$(screen_boot_id)"
  read_battery_state_complete
  battery_now_level="$battery_level"
  battery_now_power="$battery_power"

  battery_file="$NB_RUN_DIR/automation.battery"
  battery_saved_boot=""
  battery_saved_level=""
  battery_saved_power=""
  battery_saved_checked=""
  battery_saved_cycle=""
  if [ -f "$battery_file" ]; then
    while IFS='=' read -r battery_key battery_val; do
      case "$battery_key" in
        boot_id) battery_saved_boot="$battery_val" ;;
        level) battery_saved_level="$battery_val" ;;
        power) battery_saved_power="$battery_val" ;;
        checked) battery_saved_checked="$battery_val" ;;
        cycle) battery_saved_cycle="$battery_val" ;;
      esac
    done < "$battery_file"
  fi
  case "$battery_saved_level" in
    ''|*[!0-9]*) battery_saved_level="" ;;
    *) [ "$battery_saved_level" -le 100 ] || battery_saved_level="" ;;
  esac
  case "$battery_saved_power" in charging|battery) ;; *) battery_saved_power="" ;; esac

  battery_saved_ok=1
  [ "$battery_saved_boot" = "$battery_boot_id" ] || battery_saved_ok=0
  case "$battery_saved_checked" in ''|*[!0-9]*) battery_saved_ok=0 ;; esac
  case "$battery_saved_cycle" in ''|*[!0-9]*) battery_saved_ok=0 ;; esac
  battery_gap=0
  if [ "$battery_saved_ok" = 1 ]; then
    [ "$battery_saved_cycle" = "$((eval_cycle - 1))" ] || battery_gap=1
    battery_since_check=$((battery_now_epoch - battery_saved_checked))
    if [ "$battery_since_check" -lt 0 ] || [ "$battery_since_check" -gt "$BATTERY_POLL_MAX_GAP" ]; then
      battery_gap=1
    fi
  fi

  battery_prev_level=""
  battery_prev_power=""
  if [ "$battery_saved_ok" = 1 ] && [ "$battery_gap" = 0 ]; then
    battery_prev_level="$battery_saved_level"
    battery_prev_power="$battery_saved_power"
  fi

  battery_write_level="$battery_now_level"
  battery_write_power="$battery_now_power"
  if [ -z "$battery_write_level" ] && [ "$battery_saved_ok" = 1 ] && [ "$battery_gap" = 0 ]; then
    battery_write_level="$battery_saved_level"
  fi
  if [ -z "$battery_write_power" ] && [ "$battery_saved_ok" = 1 ] && [ "$battery_gap" = 0 ]; then
    battery_write_power="$battery_saved_power"
  fi
  if [ -n "$battery_write_level" ] || [ -n "$battery_write_power" ]; then
    battery_tmp="$battery_file.$$"
    {
      printf 'boot_id=%s\nlevel=%s\npower=%s\nchecked=%s\ncycle=%s\n' \
        "$battery_boot_id" "${battery_write_level:-unknown}" "${battery_write_power:-unknown}" "$battery_now_epoch" "$eval_cycle"
    } > "$battery_tmp" && {
      chmod 0600 "$battery_tmp" 2>/dev/null || true
      mv -f "$battery_tmp" "$battery_file" 2>/dev/null || true
    }
  fi
}

ensure_peer_queried() {
  [ "$peer_query_done" = 1 ] && return 0
  peer_query_done=1
  evaluate_status="$(automation_status_json || true)"
  case "$evaluate_status" in
    *'"daemonStatus"'*)
      peer_state_file="$NB_RUN_DIR/automation.peers.state"
      peer_baseline=1
      if [ -f "$peers_snapshot" ] && [ -f "$peer_state_file" ]; then
        peer_saved_boot=""
        peer_saved_checked=""
        peer_saved_cycle=""
        while IFS='=' read -r peer_key peer_val; do
          case "$peer_key" in
            boot_id) peer_saved_boot="$peer_val" ;;
            checked) peer_saved_checked="$peer_val" ;;
            cycle) peer_saved_cycle="$peer_val" ;;
          esac
        done < "$peer_state_file"
        if [ "$peer_saved_boot" = "$(screen_boot_id)" ]; then
          case "$peer_saved_checked" in
            ''|*[!0-9]*) ;;
            *)
              case "$peer_saved_cycle" in
                ''|*[!0-9]*) ;;
                *)
                  if [ "$peer_saved_cycle" = "$((eval_cycle - 1))" ]; then
                    peer_now_epoch="$(date '+%s')"
                    peer_since_check=$((peer_now_epoch - peer_saved_checked))
                    if [ "$peer_since_check" -ge 0 ] && [ "$peer_since_check" -le "$PEER_POLL_MAX_GAP" ]; then
                      peer_baseline=0
                    fi
                  fi
                  ;;
              esac
              ;;
          esac
        fi
      fi
      peer_status_rows "$evaluate_status" > "$peers_snapshot_new" || true
      if [ "$peer_baseline" = 0 ]; then
        peer_transitions "$peers_snapshot" "$peers_snapshot_new" >> "$transition_file" || true
      fi
      chmod 0600 "$peers_snapshot_new" 2>/dev/null || true
      mv -f "$peers_snapshot_new" "$peers_snapshot" 2>/dev/null || true
      peer_state_tmp="$peer_state_file.$$"
      printf 'boot_id=%s\nchecked=%s\ncycle=%s\n' "$(screen_boot_id)" "$(date '+%s')" "$eval_cycle" > "$peer_state_tmp" && {
        chmod 0600 "$peer_state_tmp" 2>/dev/null || true
        mv -f "$peer_state_tmp" "$peer_state_file" 2>/dev/null || true
      }
      ;;
  esac
}

evaluate_rules() {
  acquire_lock || return 1
  occurrence_actions="$NB_RUN_DIR/automation.actions.$$"
  rules_tmp="$NB_RUN_DIR/automation.rules.$$"
  transition_file="$NB_RUN_DIR/automation.events.$$"
  peers_snapshot="$NB_RUN_DIR/automation.peers"
  peers_snapshot_new="$NB_RUN_DIR/automation.peers.$$"
  : > "$occurrence_actions" || { release_lock; return 1; }
  : > "$transition_file" || { rm -f "$transition_file"; release_lock; return 1; }
  list_rules > "$rules_tmp" || { rm -f "$rules_tmp" "$occurrence_actions" "$transition_file"; release_lock; return 1; }
  next_eval_cycle
  # No enabled automation rules: do not query screen, peers or status at all.
  if ! awk -F '\t' '$4 == 1 { found = 1 } END { exit !found }' "$rules_tmp"; then
    rm -f "$rules_tmp" "$occurrence_actions" "$transition_file"
    release_lock
    return 0
  fi
  now_hhmm="$(date '+%H:%M')"
  event_occurrence="$(date '+%Y-%m-%dT%H:%M')"
  screen_query_done=0
  battery_query_done=0
  peer_query_done=0
  screen_now_state=""
  screen_now_epoch=0
  battery_now_level=""
  battery_now_power=""
  battery_prev_level=""
  battery_prev_power=""
  while IFS="$(printf '\t')" read -r parsed_id parsed_name parsed_action parsed_enabled parsed_mode parsed_conditions parsed_notify; do
    [ "$parsed_enabled" = 1 ] || continue
    max_screen_duration=0
    has_range=0
    for parsed_condition in $(printf '%s' "$parsed_conditions" | tr ',' ' '); do
      case "$parsed_condition" in
        screen-on:*|screen-off:*)
          parsed_duration="${parsed_condition#*:}"
          [ "$parsed_duration" -gt "$max_screen_duration" ] && max_screen_duration="$parsed_duration"
          ;;
        range:*) has_range=1 ;;
      esac
    done
    if [ "$has_range" = 1 ]; then
      update_rule_range_state "$parsed_id" "$parsed_conditions" "$now_hhmm"
    fi
    schedule_tolerance=300
    if [ "$parsed_mode" = all ] && [ "$max_screen_duration" -gt 0 ]; then
      schedule_tolerance=$((300 + max_screen_duration))
    fi
    condition_count=0
    time_total=0
    time_matched=0
    due_occurrences=""
    matched_event=0
    range_any_entry=0
    has_screen=0
    has_battery=0
    has_peer=0
    has_duration_screen=0
    screen_condition_count=0
    battery_condition_count=0
    # Pass 1: time conditions (cheapest, local only).
    for parsed_condition in $(printf '%s' "$parsed_conditions" | tr ',' ' '); do
      condition_count=$((condition_count + 1))
      case "$parsed_condition" in
        screen-on|screen-off) has_screen=1; screen_condition_count=$((screen_condition_count + 1)) ;;
        screen-on:*|screen-off:*) has_screen=1; has_duration_screen=1; screen_condition_count=$((screen_condition_count + 1)) ;;
        battery\<=*|battery\>=*|power:charging|power:battery)
          has_battery=1
          battery_condition_count=$((battery_condition_count + 1))
          ;;
        peer-online:*|peer-offline:*|peer-type:*) has_peer=1 ;;
        range:*)
          time_total=$((time_total + 1))
          range_level=0
          range_matches_now "$parsed_condition" "$now_hhmm" && range_level=1
          range_entry=0
          grep -Fxq -- "range-entry:$parsed_id:$parsed_condition" "$transition_file" && range_entry=1
          if [ "$parsed_mode" = all ]; then
            [ "$range_level" = 1 ] && time_matched=$((time_matched + 1))
            [ "$range_entry" = 1 ] && matched_event=1
          elif [ "$range_entry" = 1 ]; then
            time_matched=$((time_matched + 1))
            matched_event=1
            range_any_entry=1
          fi
          ;;
        *)
          time_total=$((time_total + 1))
          occurrence="$(schedule_occurrence "$parsed_condition" "$schedule_tolerance" 2>/dev/null || true)"
          if [ -n "$occurrence" ]; then
            time_matched=$((time_matched + 1))
            case " $due_occurrences " in *" $occurrence "*) ;; *) due_occurrences="${due_occurrences}${due_occurrences:+ }$occurrence" ;; esac
          fi
          ;;
      esac
    done

    if [ "$parsed_mode" = all ]; then
      # Short-circuit: a failed time gate skips all lower-priority queries.
      if [ "$time_total" -gt 0 ] && [ "$time_matched" -lt "$time_total" ]; then
        continue
      fi
      if [ "$has_screen" = 0 ] && [ "$has_battery" = 0 ] && [ "$has_peer" = 0 ]; then
        if [ -n "$due_occurrences" ]; then
          set -- $due_occurrences
          [ "$#" -eq 1 ] || continue
          evaluate_occurrence "$parsed_id" "$parsed_name" "$parsed_action" "$parsed_notify" "$1"
        elif [ "$matched_event" = 1 ]; then
          evaluate_occurrence "$parsed_id" "$parsed_name" "$parsed_action" "$parsed_notify" "$event_occurrence"
        fi
        continue
      fi
    else
      # 'any': a matching time condition fires immediately without querying
      # screen or peer state.
      if [ "$time_matched" -gt 0 ]; then
        for due_occurrence in $due_occurrences; do
          evaluate_occurrence "$parsed_id" "$parsed_name" "$parsed_action" "$parsed_notify" "$due_occurrence"
        done
        if [ "$range_any_entry" = 1 ]; then
          case " $due_occurrences " in
            *" $event_occurrence "*) ;;
            *) evaluate_occurrence "$parsed_id" "$parsed_name" "$parsed_action" "$parsed_notify" "$event_occurrence" ;;
          esac
        fi
        time_fired_now=0
        case " $due_occurrences " in *" $event_occurrence "*) time_fired_now=1 ;; esac
        [ "$range_any_entry" = 1 ] && time_fired_now=1
        if [ "$time_fired_now" = 1 ] || { [ "$has_screen" = 0 ] && [ "$has_battery" = 0 ] && [ "$has_peer" = 0 ]; }; then
          continue
        fi
      elif [ "$has_screen" = 0 ] && [ "$has_battery" = 0 ] && [ "$has_peer" = 0 ]; then
        continue
      fi
    fi

    # Pass 2: lower-priority conditions, queried in order screen -> battery
    # -> peer. A lower level is only queried when the previous level allows it.
    lower_matched=0
    if [ "$has_screen" = 1 ]; then
      ensure_screen_queried
      if [ "$has_duration_screen" = 1 ]; then
        update_rule_screen_timer "$parsed_id" "$parsed_conditions" "$screen_now_state" "$screen_now_epoch"
      fi
      for parsed_condition in $(printf '%s' "$parsed_conditions" | tr ',' ' '); do
        case "$parsed_condition" in
          screen-on|screen-off)
            if [ "$parsed_mode" = all ] && [ "$condition_count" -gt 1 ]; then
              if [ "$screen_now_state" = "${parsed_condition#screen-}" ]; then
                lower_matched=$((lower_matched + 1))
                if grep -Fxq -- "$parsed_condition" "$transition_file"; then
                  matched_event=1
                fi
              fi
            elif grep -Fxq -- "$parsed_condition" "$transition_file"; then
              lower_matched=$((lower_matched + 1))
              matched_event=1
            fi
            ;;
          screen-on:*|screen-off:*)
            if [ "$parsed_mode" = all ]; then
              if grep -Fxq -- "screen-level:$parsed_id:$parsed_condition" "$transition_file"; then
                lower_matched=$((lower_matched + 1))
              fi
              if grep -Fxq -- "screen-duration:$parsed_id:$parsed_condition" "$transition_file"; then
                matched_event=1
              fi
            elif grep -Fxq -- "screen-duration:$parsed_id:$parsed_condition" "$transition_file"; then
              lower_matched=$((lower_matched + 1))
              matched_event=1
            fi
            ;;
        esac
      done
      if [ "$parsed_mode" = all ]; then
        [ "$lower_matched" -eq "$screen_condition_count" ] || continue
      elif [ "$lower_matched" -gt 0 ]; then
        # 'any' already satisfied by the higher-priority screen level.
        evaluate_occurrence "$parsed_id" "$parsed_name" "$parsed_action" "$parsed_notify" "$event_occurrence"
        continue
      fi
    fi
    if [ "$has_battery" = 1 ]; then
      ensure_battery_queried
      battery_matched=0
      for parsed_condition in $(printf '%s' "$parsed_conditions" | tr ',' ' '); do
        case "$parsed_condition" in
          battery\<=*|battery\>=*|power:charging|power:battery)
            battery_current_matched=0
            battery_current_event=0
            battery_condition_matches "$parsed_condition" && battery_current_matched=1
            battery_condition_entered "$parsed_condition" && battery_current_event=1
            if [ "$parsed_mode" = all ] && [ "$condition_count" -gt 1 ]; then
              if [ "$battery_current_matched" = 1 ]; then
                battery_matched=$((battery_matched + 1))
                lower_matched=$((lower_matched + 1))
                [ "$battery_current_event" = 1 ] && matched_event=1
              fi
            elif [ "$battery_current_event" = 1 ] && [ "$battery_current_matched" = 1 ]; then
              battery_matched=$((battery_matched + 1))
              lower_matched=$((lower_matched + 1))
              matched_event=1
            fi
            ;;
        esac
      done
      if [ "$parsed_mode" = all ]; then
        [ "$battery_matched" -eq "$battery_condition_count" ] || continue
      elif [ "$battery_matched" -gt 0 ]; then
        # 'any' already satisfied by the higher-priority battery level.
        evaluate_occurrence "$parsed_id" "$parsed_name" "$parsed_action" "$parsed_notify" "$event_occurrence"
        continue
      fi
    fi
    if [ "$has_peer" = 1 ]; then
      ensure_peer_queried
      for parsed_condition in $(printf '%s' "$parsed_conditions" | tr ',' ' '); do
        case "$parsed_condition" in
          peer-online:*|peer-offline:*|peer-type:*)
            if grep -Fxq -- "$parsed_condition" "$transition_file"; then
              lower_matched=$((lower_matched + 1))
              matched_event=1
            fi
            ;;
        esac
      done
      if [ "$parsed_mode" = any ] && [ "$lower_matched" -gt 0 ]; then
        evaluate_occurrence "$parsed_id" "$parsed_name" "$parsed_action" "$parsed_notify" "$event_occurrence"
        continue
      fi
    fi

    matched_conditions=$((time_matched + lower_matched))
    [ "$matched_conditions" -gt 0 ] || continue
    if [ "$parsed_mode" = all ]; then
      [ "$matched_conditions" -eq "$condition_count" ] || continue
      if [ -n "$due_occurrences" ]; then
        set -- $due_occurrences
        [ "$#" -eq 1 ] || continue
        evaluate_occurrence "$parsed_id" "$parsed_name" "$parsed_action" "$parsed_notify" "$1"
      elif [ "$matched_event" = 1 ]; then
        evaluate_occurrence "$parsed_id" "$parsed_name" "$parsed_action" "$parsed_notify" "$event_occurrence"
      fi
    elif [ "$matched_event" = 1 ]; then
      evaluate_occurrence "$parsed_id" "$parsed_name" "$parsed_action" "$parsed_notify" "$event_occurrence"
    fi
  done < "$rules_tmp"
  rm -f "$rules_tmp" "$occurrence_actions" "$transition_file" "$peers_snapshot_new"
  release_lock
}


if [ "${NB_AUTOMATION_LIBRARY_ONLY:-0}" != 1 ]; then
case "${1:-}" in
  list)
    mkdir -p "$RULE_DIR"
    list_rules
    ;;
  save)
    shift
    [ "$#" -ge 6 ] && [ "$#" -le 14 ] || exit 2
    acquire_lock || exit 1
    saved_id="$(write_rule "$@")"
    save_rc="$?"
    release_lock
    [ "$save_rc" -eq 0 ] || exit "$save_rc"
    printf '%s\n' "$saved_id"
    ;;
  delete)
    shift
    [ "$#" -eq 1 ] || exit 2
    acquire_lock || exit 1
    delete_rule "$1"
    delete_rc="$?"
    release_lock
    exit "$delete_rc"
    ;;
  evaluate)
    evaluate_rules
    ;;
  log)
    journal_list
    ;;
  *)
    echo "usage: automation.sh {list|save id-or-new name action enabled mode condition... [notify]|delete id|evaluate|log}" >&2
    echo "  action: connect|disconnect|notify; condition: once|daily|weekdays|weekly schedule, range:HH:MM-HH:MM, battery<=N|battery>=N, power:charging|power:battery, peer-online:FQDN, peer-offline:FQDN, peer-type:FQDN:P2P|Relayed, or screen-on|screen-off[:seconds]" >&2
    exit 2
    ;;
esac
fi
