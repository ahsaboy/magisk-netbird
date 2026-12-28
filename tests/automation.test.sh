#!/bin/sh
set -eu

repo_dir=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
tmp_dir=$(mktemp -d)
trap 'rm -rf "$tmp_dir"' EXIT HUP INT TERM

mkdir -p "$tmp_dir/scripts" "$tmp_dir/bin"
cp "$repo_dir/module/netbird/scripts/automation.sh" "$tmp_dir/scripts/automation.sh"
cp "$repo_dir/module/netbird/settings.sh" "$tmp_dir/settings.sh"
cat > "$tmp_dir/scripts/netbird.service" <<'SERVICE'
#!/bin/sh
printf '%s\n' "$1" >> "$NB_DIR/actions.log"
exit 0
SERVICE
chmod +x "$tmp_dir/scripts/netbird.service" "$tmp_dir/scripts/automation.sh"
cat > "$tmp_dir/bin/netbird" <<'NETBIRD'
#!/bin/sh
printf '%s\n' "$*" >> "$NB_DIR/netbird.log"
if [ -f "$NB_DIR/status.json" ]; then
  cat "$NB_DIR/status.json"
else
  printf '%s\n' '{"daemonStatus":"Disconnected"}'
fi
NETBIRD
chmod +x "$tmp_dir/bin/netbird"
cat > "$tmp_dir/bin/cmd" <<'CMD'
#!/bin/sh
printf '%s\n' "$*" >> "$NB_DIR/notifications.log"
CMD
chmod +x "$tmp_dir/bin/cmd"
cat > "$tmp_dir/bin/dumpsys" <<'DUMPSYS'
#!/bin/sh
mode="$(cat "$NB_DIR/dumpsys_mode" 2>/dev/null || echo power)"
[ "$mode" = fail ] && exit 1
printf '%s\n' "${1:-}" >> "$NB_DIR/dumpsys.log"
state="$(cat "$NB_DIR/screen" 2>/dev/null || echo on)"
case "${1:-}" in
  power)
    if [ "$mode" = power ]; then
      if [ "$state" = off ]; then
        printf 'Power Manager State:\n  mWakefulness=Dozing\n  mLastSleepTime=100 (200 ms ago)\nmWakefulness=1\n'
      else
        printf 'Power Manager State:\n  mWakefulness=Awake\nmWakefulness=1\n'
      fi
    else
      printf 'Power Manager State:\n  mWakefulness=1\nDisplay Power: com.android.server.power.PowerManagerService$3@1234\n'
    fi
    ;;
  window)
    if [ "$mode" = window ]; then
      if [ "$state" = off ]; then
        printf '  screenState=SCREEN_STATE_OFF\n  interactiveState=INTERACTIVE_STATE_SLEEP\n'
      else
        printf '  screenState=SCREEN_STATE_ON\n  interactiveState=INTERACTIVE_STATE_AWAKE\n'
      fi
    else
      printf 'Window Manager Policy State\n'
    fi
    ;;
  deviceidle)
    if [ "$mode" = idle ]; then
      [ "$state" = off ] && printf '  mScreenOn=false\n' || printf '  mScreenOn=true\n'
    fi
    ;;
  battery)
    if [ -f "$NB_DIR/battery_dump" ]; then
      cat "$NB_DIR/battery_dump"
    else
      exit 1
    fi
    ;;
esac
DUMPSYS
chmod +x "$tmp_dir/bin/dumpsys"

export NB_DIR="$tmp_dir"
export NB_WATCHDOG=off
automation="$tmp_dir/scripts/automation.sh"
schedule="daily:$(date -d '1 minute ago' '+%H:%M')"
second_schedule="daily:$(date -d '2 minutes ago' '+%H:%M')"
rule_id="$(sh "$automation" save '' "Night disconnect" disconnect 1 all "$schedule")"
notify_id="$(sh "$automation" save '' "Notify disconnect" disconnect 1 all "$schedule" 1)"
localized_id="$(sh "$automation" save '' '夜间连接规则' connect 0 all "$schedule")"
case "$rule_id" in auto-[a-f0-9][a-f0-9][a-f0-9][a-f0-9][a-f0-9][a-f0-9][a-f0-9][a-f0-9]) ;; *) exit 1 ;; esac

if sh "$automation" save '' bad-name 'disconnect;id' 1 all "$schedule" >/dev/null 2>&1; then
  echo "unsafe action was accepted" >&2
  exit 1
fi

list_output="$(sh "$automation" list)"
printf '%s\n' "$list_output" | grep -F "$rule_id$(printf '\t')Night disconnect$(printf '\t')disconnect$(printf '\t')1" >/dev/null
printf '%s\n' "$list_output" | grep -F "$localized_id$(printf '\t')夜间连接规则" >/dev/null
printf '%s\n' "$list_output" | grep -F "$notify_id$(printf '\t')Notify disconnect$(printf '\t')disconnect$(printf '\t')1$(printf '\t')all$(printf '\t')$schedule$(printf '\t')1" >/dev/null

sh "$automation" evaluate
sh "$automation" evaluate
journal="$tmp_dir/run/automation.log"
negative_id="$(TZ=Etc/GMT+8 sh "$automation" save '' 'West timezone' disconnect 1 any "daily:$(TZ=Etc/GMT+8 date -d '1 minute ago' '+%H:%M')")"
TZ=Etc/GMT+8 sh "$automation" evaluate
TZ=Etc/GMT+8 sh "$automation" evaluate
[ "$(grep -c "key=$negative_id:" "$journal")" = 1 ]
grep -F "rule=$rule_id action=disconnect event=skipped key=$rule_id:" "$journal" >/dev/null
sh "$automation" log | grep -F "event=skipped" >/dev/null
if grep -F 'Notify disconnect' "$tmp_dir/notifications.log" >/dev/null 2>&1; then
  echo "skipped result should not send a notification" >&2
  exit 1
fi
forged_ts="$(date '+%Y-%m-%dT%H:%M:%S%z' | sed 's/\([+-][0-9][0-9]\)\([0-9][0-9]\)$/\1:\2/')"
forged_record="v=1 ts=$forged_ts rule=$localized_id action=connect event=success key=$rule_id:$(date '+%Y-%m-%dT%H:%M')"
printf '%s\n' "$forged_record" >> "$journal"
if sh "$automation" log | grep -F "$forged_record" >/dev/null; then
  echo "journal accepted a mismatched rule/key record" >&2
  exit 1
fi

connect_id="$(sh "$automation" save '' 'Ordered connect' connect 1 all "$schedule")"
sh "$automation" evaluate
[ ! -f "$tmp_dir/actions.log" ]
grep -F "rule=$connect_id action=connect event=conflict key=$connect_id:" "$journal" >/dev/null
sh "$automation" evaluate
[ ! -f "$tmp_dir/actions.log" ]
any_second_schedule="$second_schedule"
any_id="$(sh "$automation" save '' 'Any matching' connect 1 any "$schedule" "$any_second_schedule")"
all_id="$(sh "$automation" save '' 'All matching' connect 1 all "$schedule" "$schedule")"
sh "$automation" evaluate
[ "$(grep -c '^up$' "$tmp_dir/actions.log")" = 1 ]
sh "$automation" evaluate
[ "$(grep -c '^up$' "$tmp_dir/actions.log")" = 1 ]

rotate_id="$(sh "$automation" save '' 'Rotation checkpoint' connect 1 all "$schedule")"
old_key="$rule_id:$(date -d '1 minute ago' '+%Y-%m-%dT%H:%M')"
old_record="v=1 ts=$(date '+%Y-%m-%dT%H:%M:%S%z' | sed 's/\([+-][0-9][0-9]\)\([0-9][0-9]\)$/\1:\2/') rule=$rule_id action=disconnect event=skipped key=$old_key"
count=0
while [ "$count" -lt 6000 ]; do
  printf '%s\n' "$old_record" >> "$journal"
  count=$((count + 1))
done
sh "$automation" evaluate
[ -f "$tmp_dir/run/automation.checkpoint" ]
[ -f "$journal.1" ]
[ "$(wc -c < "$journal" | tr -d ' ')" -lt 262144 ]
sh "$automation" evaluate
[ "$(grep -c '^up$' "$tmp_dir/actions.log")" = 1 ]

# --- notify action and peer online/offline/type transitions ---
peer_schedule="daily:$(date -d '3 minutes ago' '+%H:%M')"
action_notify_id="$(sh "$automation" save '' 'Scheduled notice' notify 1 all "$peer_schedule")"
sh "$automation" evaluate
grep -F "rule=$action_notify_id action=notify event=success key=$action_notify_id:" "$journal" >/dev/null
grep -F 'Scheduled notice' "$tmp_dir/notifications.log" >/dev/null
[ "$(grep -c '^up$' "$tmp_dir/actions.log")" = 1 ]

if sh "$automation" save '' 'Bad peer condition' notify 1 all 'peer-online:bad peer' >/dev/null 2>&1; then
  echo "invalid peer condition was accepted" >&2
  exit 1
fi
if sh "$automation" save '' 'Bad peer type' notify 1 all 'peer-type:peer-a.example:Direct' >/dev/null 2>&1; then
  echo "invalid peer connection type was accepted" >&2
  exit 1
fi

online_id="$(sh "$automation" save '' 'Peer came online' notify 1 all 'peer-online:peer-a.example')"
offline_id="$(sh "$automation" save '' 'Peer went offline' notify 1 all 'peer-offline:peer-a.example')"
type_id="$(sh "$automation" save '' 'Peer became relayed' notify 1 all 'peer-type:peer-a.example:Relayed')"
printf '%s\n' '{"daemonStatus":"Connected","peers":{"details":[{"fqdn":"peer-a.example","status":"Disconnected","connectionType":""}]}}' > "$tmp_dir/status.json"
sh "$automation" evaluate
for peer_notice in 'Peer came online' 'Peer went offline' 'Peer became relayed'; do
  if grep -F "$peer_notice" "$tmp_dir/notifications.log" >/dev/null; then
    echo "peer transition fired without a change: $peer_notice" >&2
    exit 1
  fi
done
printf '%s\n' '{"daemonStatus":"Connected","peers":{"details":[{"fqdn":"peer-a.example","status":"Connected","connectionType":"P2P"}]}}' > "$tmp_dir/status.json"
sh "$automation" evaluate
sh "$automation" evaluate
[ "$(grep -c 'Peer came online' "$tmp_dir/notifications.log")" = 1 ]
grep -F "rule=$online_id action=notify event=success key=$online_id:" "$journal" >/dev/null
if grep -F 'Peer became relayed' "$tmp_dir/notifications.log" >/dev/null; then
  echo "peer type rule fired without a type change" >&2
  exit 1
fi
printf '%s\n' '{"daemonStatus":"Connected","peers":{"details":[{"fqdn":"peer-a.example","status":"Connected","connectionType":"Relayed"}]}}' > "$tmp_dir/status.json"
sh "$automation" evaluate
[ "$(grep -c 'Peer became relayed' "$tmp_dir/notifications.log")" = 1 ]
[ "$(grep -c 'Peer came online' "$tmp_dir/notifications.log")" = 1 ]
printf '%s\n' '{"daemonStatus":"Connected","peers":{"details":[{"fqdn":"peer-a.example","status":"Disconnected","connectionType":"Relayed"}]}}' > "$tmp_dir/status.json"
sh "$automation" evaluate
[ "$(grep -c 'Peer went offline' "$tmp_dir/notifications.log")" = 1 ]
grep -F "rule=$offline_id action=notify event=success key=$offline_id:" "$journal" >/dev/null
grep -F "rule=$type_id action=notify event=success key=$type_id:" "$journal" >/dev/null
rm -f "$tmp_dir/status.json"


# --- screen state conditions (pure state + duration) ---
count_notice() {
  grep -F "NetBird 自动化：$1" "$tmp_dir/notifications.log" 2>/dev/null | wc -l | tr -d ' ' || true
}
read_screen_state_cli() {
  NB_AUTOMATION_LIBRARY_ONLY=1 sh -c '. "$0"; read_screen_state' "$automation"
}
set_screen_mode() {
  printf '%s\n' "$1" > "$tmp_dir/dumpsys_mode"
}
set_screen_value() {
  printf '%s\n' "$1" > "$tmp_dir/screen"
}

set_screen_value on
set_screen_mode power
[ "$(read_screen_state_cli)" = on ]
set_screen_value off
[ "$(read_screen_state_cli)" = off ]
set_screen_mode window
[ "$(read_screen_state_cli)" = off ]
set_screen_value on
[ "$(read_screen_state_cli)" = on ]
set_screen_mode idle
set_screen_value off
[ "$(read_screen_state_cli)" = off ]
set_screen_mode fail
[ "$(read_screen_state_cli)" = unknown ]
set_screen_mode power
set_screen_value on

for bad_screen_cond in 'screen-off:' 'screen-off:-1' 'screen-off:abc' 'screen-off:01' 'screen-off:86401' 'screen-on:1:2'; do
  if sh "$automation" save '' 'Bad screen cond' notify 1 all "$bad_screen_cond" >/dev/null 2>&1; then
    echo "invalid screen condition accepted: $bad_screen_cond" >&2
    exit 1
  fi
done

screen_dur_id="$(sh "$automation" save '' 'Screen dur sixty' notify 1 all 'screen-off:60')"
screen_zero_id="$(sh "$automation" save '' 'Screen zero off' notify 1 any 'screen-off:0')"
screen_pure_any_id="$(sh "$automation" save '' 'Screen pure any' notify 1 any 'screen-off')"
screen_pure_all_id="$(sh "$automation" save '' 'Screen pure all alone' notify 1 all 'screen-off')"
screen_on_dur_id="$(sh "$automation" save '' 'Screen on ten' notify 1 any 'screen-on:10')"
screen_guard_id="$(sh "$automation" save '' 'Screen guard peer' notify 1 all 'peer-online:screen-peer.example' 'screen-off')"

rm -f "$tmp_dir/run/automation.screen"
sh "$automation" evaluate
sh "$automation" evaluate
[ "$(count_notice 'Screen zero off')" = 0 ]
[ "$(count_notice 'Screen pure any')" = 0 ]

# Screen turns off: :0 fires once, pure any fires on edge, duration 60 waits.
set_screen_value off
sh "$automation" evaluate
sh "$automation" evaluate
[ "$(count_notice 'Screen zero off')" = 1 ]
[ "$(count_notice 'Screen pure any')" = 1 ]
[ "$(count_notice 'Screen dur sixty')" = 0 ]
[ "$(count_notice 'Screen pure all alone')" = 1 ]

# Unknown read must not reset the continuous timer or fire anything.
screen_before_since="$(sed -n 's/^since=//p' "$tmp_dir/run/automation.screen")"
set_screen_mode fail
sh "$automation" evaluate
[ "$(sed -n 's/^state=//p' "$tmp_dir/run/automation.screen")" = off ]
[ "$(sed -n 's/^since=//p' "$tmp_dir/run/automation.screen")" = "$screen_before_since" ]
set_screen_mode power

# Cross the 60s threshold once; repeated evaluations must not re-fire.
screen_sixty_ago="$(( $(date '+%s') - 65 ))"
dur_timer="$tmp_dir/run/automation.screen.$screen_dur_id"
sed "s/^since=.*/since=$screen_sixty_ago/" "$dur_timer" > "$dur_timer.tmp"
mv -f "$dur_timer.tmp" "$dur_timer"
sh "$automation" evaluate
sh "$automation" evaluate
[ "$(count_notice 'Screen dur sixty')" = 1 ]

# Pure state in all is a guard for peer events, not a standalone trigger.
printf '%s\n' '{"daemonStatus":"Connected","peers":{"details":[{"fqdn":"screen-peer.example","status":"Disconnected","connectionType":""}]}}' > "$tmp_dir/status.json"
sh "$automation" evaluate
printf '%s\n' '{"daemonStatus":"Connected","peers":{"details":[{"fqdn":"screen-peer.example","status":"Connected","connectionType":"P2P"}]}}' > "$tmp_dir/status.json"
sh "$automation" evaluate
[ "$(count_notice 'Screen guard peer')" = 1 ]
[ "$(count_notice 'Screen pure all alone')" = 1 ]

# With screen back on, the same peer-online transition must not satisfy guard.
set_screen_value on
sh "$automation" evaluate
[ "$(count_notice 'Screen on ten')" = 0 ]
printf '%s\n' '{"daemonStatus":"Connected","peers":{"details":[{"fqdn":"screen-peer.example","status":"Disconnected","connectionType":""}]}}' > "$tmp_dir/status.json"
sh "$automation" evaluate
printf '%s\n' '{"daemonStatus":"Connected","peers":{"details":[{"fqdn":"screen-peer.example","status":"Connected","connectionType":"P2P"}]}}' > "$tmp_dir/status.json"
sh "$automation" evaluate
[ "$(count_notice 'Screen guard peer')" = 1 ]
[ "$(count_notice 'Screen pure any')" = 1 ]

# screen-on:10 fires once after crossing 10s, and does not fire across reboot.
screen_twelve_ago="$(( $(date '+%s') - 12 ))"
on_timer="$tmp_dir/run/automation.screen.$screen_on_dur_id"
sed "s/^since=.*/since=$screen_twelve_ago/" "$on_timer" > "$on_timer.tmp"
mv -f "$on_timer.tmp" "$on_timer"
sh "$automation" evaluate
sh "$automation" evaluate
[ "$(count_notice 'Screen on ten')" = 1 ]
sed "s/^boot_id=.*/boot_id=other-boot/" "$on_timer" > "$on_timer.tmp"
mv -f "$on_timer.tmp" "$on_timer"
sh "$automation" evaluate
[ "$(count_notice 'Screen on ten')" = 1 ]

for screen_rule_id in "$screen_dur_id" "$screen_zero_id" "$screen_pure_any_id" "$screen_pure_all_id" "$screen_on_dur_id" "$screen_guard_id"; do
  sh "$automation" delete "$screen_rule_id"
done
rm -f "$tmp_dir/status.json" "$tmp_dir/run/automation.screen"

# --- time range gating and priority short-circuit ---
for bad_range in 'range:22:00-22:00' 'range:25:00-01:00' 'range:22:00' 'range:22:00-' 'range:aa:00-01:00'; do
  if sh "$automation" save '' 'Bad range' notify 1 all "$bad_range" >/dev/null 2>&1; then
    echo "invalid range condition accepted: $bad_range" >&2
    exit 1
  fi
done

outside_range="range:$(date -d '2 hours ago' '+%H:%M')-$(date -d '1 hour ago' '+%H:%M')"
inside_range="range:$(date -d '1 hour ago' '+%H:%M')-$(date -d '1 hour' '+%H:%M')"
if NB_AUTOMATION_LIBRARY_ONLY=1 sh -c '. "$0"; range_matches_now "$1" "$2"' "$automation" "$outside_range" "$(date '+%H:%M')"; then
  echo "outside range matched current time" >&2
  exit 1
fi
NB_AUTOMATION_LIBRARY_ONLY=1 sh -c '. "$0"; range_matches_now "$1" "$2"' "$automation" "$inside_range" "$(date '+%H:%M')"
for range_case in '21:59:1' '22:00:0' '23:59:0' '00:00:0' '06:59:0' '07:00:1'; do
  range_time="${range_case%:*}"
  range_want="${range_case##*:}"
  if NB_AUTOMATION_LIBRARY_ONLY=1 sh -c '. "$0"; range_matches_now "$1" "$2"' "$automation" 'range:22:00-07:00' "$range_time"; then
    range_rc=0
  else
    range_rc=1
  fi
  [ "$range_rc" = "$range_want" ] || { echo "range match mismatch at $range_time" >&2; exit 1; }
done

# No screen rules: evaluate must not query dumpsys.
rm -f "$tmp_dir/dumpsys.log" "$tmp_dir/status.json"
sh "$automation" evaluate
[ ! -s "$tmp_dir/dumpsys.log" ]

# Time gate blocks screen queries and window timer outside the range.
set_screen_value off
set_screen_mode power
rm -f "$tmp_dir/run/automation.ranges" "$tmp_dir/dumpsys.log"
gated_id="$(sh "$automation" save '' 'Gated screen' notify 1 all "$outside_range" 'screen-off:60')"
rm -f "$tmp_dir/dumpsys.log"
sh "$automation" evaluate
[ ! -s "$tmp_dir/dumpsys.log" ]
[ ! -f "$tmp_dir/run/automation.screen.$gated_id" ]
[ "$(count_notice 'Gated screen')" = 0 ]

sh "$automation" save "$gated_id" 'Gated screen' notify 1 all "$inside_range" 'screen-off:60' >/dev/null
sh "$automation" evaluate
[ -s "$tmp_dir/dumpsys.log" ]
[ -f "$tmp_dir/run/automation.screen.$gated_id" ]
[ "$(count_notice 'Gated screen')" = 0 ]

# Outside the window the per-rule timer file is left untouched.
gated_rule_file="$tmp_dir/automation/rules/$gated_id.conf"
sed "s|^condition=$inside_range$|condition=$outside_range|" "$gated_rule_file" > "$gated_rule_file.tmp"
mv -f "$gated_rule_file.tmp" "$gated_rule_file"
gated_timer="$tmp_dir/run/automation.screen.$gated_id"
old_epoch="$(( $(date '+%s') - 120 ))"
sed -e "s/^since=.*/since=$old_epoch/" -e "s/^checked=.*/checked=$old_epoch/" "$gated_timer" > "$gated_timer.tmp"
mv -f "$gated_timer.tmp" "$gated_timer"
cp "$gated_timer" "$tmp_dir/gated_timer.before"
sh "$automation" evaluate
cmp -s "$gated_timer" "$tmp_dir/gated_timer.before"
[ "$(count_notice 'Gated screen')" = 0 ]

# Re-entering the window after a skipped cycle resets the timer (no immediate fire).
sed "s|^condition=$outside_range$|condition=$inside_range|" "$gated_rule_file" > "$gated_rule_file.tmp"
mv -f "$gated_rule_file.tmp" "$gated_rule_file"
sh "$automation" evaluate
[ "$(count_notice 'Gated screen')" = 0 ]

# Continuous polling inside the window accumulates and fires once.
recent_epoch="$(date '+%s')"
sed -e "s/^since=.*/since=$((recent_epoch - 65))/" -e "s/^checked=.*/checked=$recent_epoch/" "$gated_timer" > "$gated_timer.tmp"
mv -f "$gated_timer.tmp" "$gated_timer"
sh "$automation" evaluate
sh "$automation" evaluate
[ "$(count_notice 'Gated screen')" = 1 ]
sh "$automation" delete "$gated_id"

# 'any' with a fresh matching time condition fires without querying screen state.
time_any_id="$(sh "$automation" save '' 'Time short circuit' notify 1 any "$inside_range" 'screen-off:60')"
rm -f "$tmp_dir/dumpsys.log"
sh "$automation" evaluate
[ "$(count_notice 'Time short circuit')" = 1 ]
[ ! -s "$tmp_dir/dumpsys.log" ]
sh "$automation" delete "$time_any_id"

# Range entry is a one-shot event for a range-only rule.
rm -f "$tmp_dir/run/automation.ranges"
range_only_id="$(sh "$automation" save '' 'Range entry' notify 1 all "$inside_range")"
sh "$automation" evaluate
sh "$automation" evaluate
[ "$(count_notice 'Range entry')" = 1 ]
sh "$automation" delete "$range_only_id"

rm -f "$tmp_dir/run/automation.ranges" "$tmp_dir/run/automation.screen.$gated_id" "$tmp_dir/run/automation.screen.$screen_dur_id" "$tmp_dir/run/automation.screen.$screen_on_dur_id"

if sh "$automation" delete auto-deadbeef >/dev/null 2>&1; then
  echo "unknown rule deletion succeeded" >&2
  exit 1
fi
sh "$automation" delete "$rule_id"
sh "$automation" delete "$notify_id"
sh "$automation" delete "$connect_id"
sh "$automation" delete "$rotate_id"
sh "$automation" delete "$localized_id"
sh "$automation" delete "$negative_id"
sh "$automation" delete "$any_id"
sh "$automation" delete "$all_id"
sh "$automation" delete "$action_notify_id"
sh "$automation" delete "$online_id"
sh "$automation" delete "$offline_id"
sh "$automation" delete "$type_id"
[ -z "$(sh "$automation" list)" ]
# Peer status is not queried when the time gate fails.
peer_gated_id="$(sh "$automation" save '' 'Gated peer' notify 1 all "$outside_range" 'peer-online:screen-peer.example')"
rm -f "$tmp_dir/netbird.log" "$tmp_dir/dumpsys.log"
sh "$automation" evaluate
[ ! -s "$tmp_dir/netbird.log" ]
[ ! -s "$tmp_dir/dumpsys.log" ]
sh "$automation" delete "$peer_gated_id"
rm -f "$tmp_dir/run/automation.ranges"
# With no enabled rules at all, evaluate must not query dumpsys or netbird.
rm -f "$tmp_dir/dumpsys.log" "$tmp_dir/netbird.log" "$tmp_dir/status.json"
sh "$automation" evaluate
[ ! -s "$tmp_dir/dumpsys.log" ]
[ ! -s "$tmp_dir/netbird.log" ]

# --- review regression coverage ---
set_screen_mode power
set_screen_value off

# Per-rule duration tokens must not leak to another rule with the same condition.
dur_a="$(sh "$automation" save '' 'Dur A' notify 1 any 'screen-off:60')"
dur_b="$(sh "$automation" save '' 'Dur B' notify 1 any 'screen-off:60')"
sh "$automation" evaluate
[ "$(count_notice 'Dur A')" = 0 ]
[ "$(count_notice 'Dur B')" = 0 ]
timer_a="$tmp_dir/run/automation.screen.$dur_a"
sed "s/^since=.*/since=$(( $(date '+%s') - 65 ))/" "$timer_a" > "$timer_a.tmp"
mv -f "$timer_a.tmp" "$timer_a"
sh "$automation" evaluate
[ "$(count_notice 'Dur A')" = 1 ]
[ "$(count_notice 'Dur B')" = 0 ]
sh "$automation" delete "$dur_a"
sh "$automation" delete "$dur_b"

# Editing/toggling a rule resets its per-rule timer.
edit_id="$(sh "$automation" save '' 'Edit reset' notify 1 any 'screen-off:60')"
sh "$automation" evaluate
[ -f "$tmp_dir/run/automation.screen.$edit_id" ]
sh "$automation" save "$edit_id" 'Edit reset' notify 0 any 'screen-off:60' >/dev/null
[ ! -f "$tmp_dir/run/automation.screen.$edit_id" ]
sh "$automation" delete "$edit_id"

# 'all' duration is a level: a later peer event still matches after threshold.
rm -f "$tmp_dir/run/automation.peers" "$tmp_dir/run/automation.peers.state"
printf '%s\n' '{"daemonStatus":"Connected","peers":{"details":[{"fqdn":"late.example","status":"Disconnected","connectionType":""}]}}' > "$tmp_dir/status.json"
peer_dur_id="$(sh "$automation" save '' 'Peer after dur' notify 1 all 'peer-online:late.example' 'screen-off:60')"
sh "$automation" evaluate
timer_pd="$tmp_dir/run/automation.screen.$peer_dur_id"
sed "s/^since=.*/since=$(( $(date '+%s') - 120 ))/" "$timer_pd" > "$timer_pd.tmp"
mv -f "$timer_pd.tmp" "$timer_pd"
sh "$automation" evaluate
[ "$(count_notice 'Peer after dur')" = 0 ]
printf '%s\n' '{"daemonStatus":"Connected","peers":{"details":[{"fqdn":"late.example","status":"Connected","connectionType":"P2P"}]}}' > "$tmp_dir/status.json"
sh "$automation" evaluate
[ "$(count_notice 'Peer after dur')" = 1 ]
sh "$automation" delete "$peer_dur_id"

# 'all' range + pure screen state fires on the screen edge inside the window.
set_screen_value on
range_screen_id="$(sh "$automation" save '' 'Range screen edge' notify 1 all "$inside_range" 'screen-off')"
sh "$automation" evaluate
[ "$(count_notice 'Range screen edge')" = 0 ]
set_screen_value off
sh "$automation" evaluate
sh "$automation" evaluate
[ "$(count_notice 'Range screen edge')" = 1 ]
sh "$automation" delete "$range_screen_id"

# A stale peer snapshot after skipped cycles must be treated as a new baseline.
rm -f "$tmp_dir/run/automation.peers" "$tmp_dir/run/automation.peers.state"
printf '%s\n' '{"daemonStatus":"Connected","peers":{"details":[{"fqdn":"stale.example","status":"Disconnected","connectionType":""}]}}' > "$tmp_dir/status.json"
stale_peer_id="$(sh "$automation" save '' 'Stale peer' notify 1 all "$inside_range" 'peer-online:stale.example')"
sh "$automation" evaluate
stale_conf="$tmp_dir/automation/rules/$stale_peer_id.conf"
sed "s|^condition=$inside_range\$|condition=$outside_range|" "$stale_conf" > "$stale_conf.tmp"
mv -f "$stale_conf.tmp" "$stale_conf"
printf '%s\n' '{"daemonStatus":"Connected","peers":{"details":[{"fqdn":"stale.example","status":"Connected","connectionType":"P2P"}]}}' > "$tmp_dir/status.json"
sh "$automation" evaluate
sed "s|^condition=$outside_range\$|condition=$inside_range|" "$stale_conf" > "$stale_conf.tmp"
mv -f "$stale_conf.tmp" "$stale_conf"
sh "$automation" evaluate
[ "$(count_notice 'Stale peer')" = 0 ]
sh "$automation" delete "$stale_peer_id"

# Unknown screen reads preserve accumulated duration across a >90s gap.
set_screen_value off
set_screen_mode power
unknown_id="$(sh "$automation" save '' 'Unknown keep' notify 1 any 'screen-off:60')"
sh "$automation" evaluate
timer_unknown="$tmp_dir/run/automation.screen.$unknown_id"
sed -e "s/^since=.*/since=$(( $(date '+%s') - 300 ))/" -e "s/^checked=.*/checked=$(( $(date '+%s') - 100 ))/" "$timer_unknown" > "$timer_unknown.tmp"
mv -f "$timer_unknown.tmp" "$timer_unknown"
set_screen_mode fail
sh "$automation" evaluate
set_screen_mode power
sh "$automation" evaluate
[ "$(count_notice 'Unknown keep')" = 1 ]
sh "$automation" delete "$unknown_id"

# all daily + long screen duration: the schedule window extends by the duration.
long_schedule="daily:$(date -d '10 minutes ago' '+%H:%M')"
long_id="$(sh "$automation" save '' 'Daily long' notify 1 all "$long_schedule" 'screen-off:600')"
sh "$automation" evaluate
[ "$(count_notice 'Daily long')" = 0 ]
timer_long="$tmp_dir/run/automation.screen.$long_id"
sed "s/^since=.*/since=$(( $(date '+%s') - 605 ))/" "$timer_long" > "$timer_long.tmp"
mv -f "$timer_long.tmp" "$timer_long"
sh "$automation" evaluate
[ "$(count_notice 'Daily long')" = 1 ]
sh "$automation" delete "$long_id"

# 'any' schedule tolerance must still evaluate lower-priority peer events.
rm -f "$tmp_dir/run/automation.peers" "$tmp_dir/run/automation.peers.state"
printf '%s\n' '{"daemonStatus":"Connected","peers":{"details":[{"fqdn":"tol.example","status":"Disconnected","connectionType":""}]}}' > "$tmp_dir/status.json"
tol_schedule="daily:$(date -d '1 minute ago' '+%H:%M')"
tol_id="$(sh "$automation" save '' 'Any tolerance' notify 1 any "$tol_schedule" 'peer-online:tol.example')"
sh "$automation" evaluate
[ "$(count_notice 'Any tolerance')" = 1 ]
printf '%s\n' '{"daemonStatus":"Connected","peers":{"details":[{"fqdn":"tol.example","status":"Connected","connectionType":"P2P"}]}}' > "$tmp_dir/status.json"
sh "$automation" evaluate
[ "$(count_notice 'Any tolerance')" = 2 ]
sh "$automation" delete "$tol_id"

# Skipped connect/disconnect results stay in the journal without notifications.
set_screen_value off
set_screen_mode power
silent_id="$(sh "$automation" save '' 'Silent connect' disconnect 1 all 'screen-on' 1)"
sh "$automation" evaluate
set_screen_value on
sh "$automation" evaluate
grep -F "rule=$silent_id action=disconnect event=skipped" "$tmp_dir/run/automation.log" >/dev/null
if grep -F 'Silent connect' "$tmp_dir/notifications.log" >/dev/null 2>&1; then
  echo "skipped screen action sent a notification" >&2
  exit 1
fi
sh "$automation" delete "$silent_id"
rm -f "$tmp_dir/status.json"

# --- battery percentage and power-source conditions ---
# No earlier test uses battery conditions, so dumpsys battery must never have
# been called. Battery rules must also keep sysfs reads lazy.
if grep -Fx 'battery' "$tmp_dir/dumpsys.log" >/dev/null 2>&1; then
  echo "battery was polled without any battery rule" >&2
  exit 1
fi
for bad_battery_cond in 'battery<=101' 'battery>=-1' 'battery<=020' 'battery<20' 'battery<=abc' 'battery>=' 'power:ac' 'power:' 'battery<=20:1'; do
  if sh "$automation" save '' 'Bad battery cond' notify 1 all "$bad_battery_cond" >/dev/null 2>&1; then
    echo "invalid battery condition accepted: $bad_battery_cond" >&2
    exit 1
  fi
done

power_root="$tmp_dir/power_supply"
empty_power_root="$tmp_dir/power_supply_empty"
mkdir -p "$power_root/battery" "$power_root/ac" "$power_root/usb" "$power_root/wireless" "$empty_power_root"
set_battery_sysfs() {
  printf '%s\n' "$1" > "$power_root/battery/capacity"
  printf '%s\n' "$2" > "$power_root/battery/status"
  printf '%s\n' "$3" > "$power_root/ac/online"
  printf '%s\n' "$4" > "$power_root/usb/online"
  printf '0\n' > "$power_root/wireless/online"
}
read_battery_cli() {
  NB_POWER_SUPPLY_DIR="$1" NB_AUTOMATION_LIBRARY_ONLY=1 sh -c '. "$0"; read_battery_state_complete; printf "%s|%s\n" "$battery_level" "$battery_power"' "$automation"
}

# Status-only fallback when there are no charger online nodes.
status_root="$tmp_dir/power_status_only"
mkdir -p "$status_root/battery"
printf '42\n' > "$status_root/battery/capacity"
for status_case in 'Charging|charging' 'Full|charging' 'Not charging|charging' 'Discharging|battery' 'Unknown|' ; do
  status_value="${status_case%%|*}"
  status_want="${status_case#*|}"
  printf '%s\n' "$status_value" > "$status_root/battery/status"
  [ "$(read_battery_cli "$status_root")" = "42|$status_want" ] || {
    echo "battery status fallback failed: $status_value" >&2
    exit 1
  }
done

export NB_POWER_SUPPLY_DIR="$power_root"
rm -f "$tmp_dir/run/automation.battery"
set_battery_sysfs 50 Discharging 0 0
[ "$(read_battery_cli "$power_root")" = '50|battery' ]
set_battery_sysfs 50 Discharging 1 0
[ "$(read_battery_cli "$power_root")" = '50|charging' ]
set_battery_sysfs 50 Discharging 0 1
[ "$(read_battery_cli "$power_root")" = '50|charging' ]

set_battery_sysfs 50 Discharging 0 0
guard_range="range:$(date -d '1 hour ago' '+%H:%M')-$(date -d '2 hours' '+%H:%M')"
battery_low_id="$(sh "$automation" save '' 'Battery low' notify 1 all 'battery<=20')"
battery_high_id="$(sh "$automation" save '' 'Battery high' notify 1 any 'battery>=80')"
power_charge_id="$(sh "$automation" save '' 'Power charging' notify 1 all 'power:charging')"
power_battery_id="$(sh "$automation" save '' 'Power battery' notify 1 all 'power:battery')"
battery_guard_id="$(sh "$automation" save '' 'Battery guard' notify 1 all "$guard_range" 'battery<=20')"

sh "$automation" evaluate
for battery_notice in 'Battery low' 'Battery high' 'Power charging' 'Power battery' 'Battery guard'; do
  [ "$(count_notice "$battery_notice")" = 0 ] || {
    echo "battery rule fired on baseline: $battery_notice" >&2
    exit 1
  }
done

# Cross below the threshold once; the guard rule fires when the battery enters
# its condition inside the active time range.
set_battery_sysfs 15 Discharging 0 0
sh "$automation" evaluate
[ "$(count_notice 'Battery low')" = 1 ]
[ "$(count_notice 'Battery guard')" = 1 ]
[ "$(count_notice 'Battery high')" = 0 ]
[ "$(count_notice 'Power charging')" = 0 ]
[ "$(count_notice 'Power battery')" = 0 ]
sh "$automation" evaluate
[ "$(count_notice 'Battery low')" = 1 ]
[ "$(count_notice 'Battery guard')" = 1 ]

# Cross above the high threshold and plug in at the same time: threshold and
# power-source edges each fire once, and repeated evaluations stay quiet.
set_battery_sysfs 85 Charging 1 0
sh "$automation" evaluate
[ "$(count_notice 'Battery high')" = 1 ]
[ "$(count_notice 'Power charging')" = 1 ]
[ "$(count_notice 'Power battery')" = 0 ]
sh "$automation" evaluate
[ "$(count_notice 'Battery high')" = 1 ]
[ "$(count_notice 'Power charging')" = 1 ]

# Unplug: the on-battery rule fires once on the transition.
set_battery_sysfs 85 Discharging 0 0
sh "$automation" evaluate
[ "$(count_notice 'Power battery')" = 1 ]
sh "$automation" evaluate
[ "$(count_notice 'Power battery')" = 1 ]

# Full/Not charging still count as external power when the charger is online.
set_battery_sysfs 100 'Not charging' 1 0
sh "$automation" evaluate
[ "$(count_notice 'Power battery')" = 1 ]
sh "$automation" delete "$battery_low_id"
sh "$automation" delete "$battery_high_id"
sh "$automation" delete "$power_charge_id"
sh "$automation" delete "$power_battery_id"
sh "$automation" delete "$battery_guard_id"

# Priority: a failed time or screen gate must not query battery at all.
# Point sysfs at an empty directory so an accidental battery query would fall
# back to dumpsys and leave an observable log entry.
NB_POWER_SUPPLY_DIR="$empty_power_root"
export NB_POWER_SUPPLY_DIR
rm -f "$tmp_dir/battery_dump"
: > "$tmp_dir/dumpsys.log"
priority_time_id="$(sh "$automation" save '' 'Time before battery' notify 1 all 'once:2000-01-01T00:00' 'battery<=50')"
sh "$automation" evaluate
if grep -Fx 'battery' "$tmp_dir/dumpsys.log" >/dev/null 2>&1; then
  echo "battery was queried after a failed time gate" >&2
  exit 1
fi
sh "$automation" delete "$priority_time_id"

set_screen_mode power
set_screen_value off
: > "$tmp_dir/dumpsys.log"
sh "$automation" evaluate
priority_screen_id="$(sh "$automation" save '' 'Screen before battery' notify 1 all 'screen-on' 'battery<=50' 1)"
sh "$automation" evaluate
if grep -Fx 'battery' "$tmp_dir/dumpsys.log" >/dev/null 2>&1; then
  echo "battery was queried after a failed screen gate" >&2
  exit 1
fi
sh "$automation" delete "$priority_screen_id"

# dumpsys battery fallback when sysfs has no usable fields.
NB_POWER_SUPPLY_DIR="$empty_power_root"
export NB_POWER_SUPPLY_DIR
cat > "$tmp_dir/battery_dump" <<'BATTERY'
Current Battery Service state:
  AC powered: false
  USB powered: true
  Wireless powered: false
  status: 2
  level: 35
BATTERY
[ "$(read_battery_cli "$empty_power_root")" = '35|charging' ]
rm -f "$tmp_dir/battery_dump"
[ "$(read_battery_cli "$empty_power_root")" = '|' ]
cat > "$tmp_dir/battery_dump" <<'BATTERY'
Current Battery Service state:
  AC powered: false
  USB powered: false
  Wireless powered: false
  status: 3
  level: 25
BATTERY
[ "$(read_battery_cli "$empty_power_root")" = '25|battery' ]

NB_POWER_SUPPLY_DIR="$empty_power_root"
export NB_POWER_SUPPLY_DIR
fallback_id="$(sh "$automation" save '' 'Fallback battery' notify 1 all 'battery<=20')"
: > "$tmp_dir/dumpsys.log"
sh "$automation" evaluate
[ "$(count_notice 'Fallback battery')" = 0 ]
cat > "$tmp_dir/battery_dump" <<'BATTERY'
Current Battery Service state:
  AC powered: true
  status: 2
  level: 15
BATTERY
sh "$automation" evaluate
[ "$(count_notice 'Fallback battery')" = 1 ]
grep -Fx 'battery' "$tmp_dir/dumpsys.log" >/dev/null
rm -f "$tmp_dir/battery_dump"
sh "$automation" evaluate
[ "$(count_notice 'Fallback battery')" = 1 ]
sh "$automation" delete "$fallback_id"

# Unknown reads preserve the previous baseline; the next real crossing fires.
NB_POWER_SUPPLY_DIR="$power_root"
export NB_POWER_SUPPLY_DIR
set_battery_sysfs 50 Discharging 0 0
unknown_battery_id="$(sh "$automation" save '' 'Unknown battery keep' notify 1 all 'battery<=20')"
sh "$automation" evaluate
[ "$(count_notice 'Unknown battery keep')" = 0 ]
NB_POWER_SUPPLY_DIR="$empty_power_root"
export NB_POWER_SUPPLY_DIR
rm -f "$tmp_dir/battery_dump"
sh "$automation" evaluate
[ "$(count_notice 'Unknown battery keep')" = 0 ]
NB_POWER_SUPPLY_DIR="$power_root"
export NB_POWER_SUPPLY_DIR
set_battery_sysfs 15 Discharging 0 0
sh "$automation" evaluate
[ "$(count_notice 'Unknown battery keep')" = 1 ]
sh "$automation" evaluate
[ "$(count_notice 'Unknown battery keep')" = 1 ]
sh "$automation" delete "$unknown_battery_id"

printf 'automation protocol tests: ok\n'
