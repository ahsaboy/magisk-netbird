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
grep -F 'notification post' "$tmp_dir/notifications.log" | grep -F 'Notify disconnect' >/dev/null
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
printf 'automation protocol tests: ok\n'
