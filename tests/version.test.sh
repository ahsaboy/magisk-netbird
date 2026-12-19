#!/bin/sh
set -eu

repo_dir=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
tmp_dir=$(mktemp -d)
trap 'rm -rf "$tmp_dir"' EXIT HUP INT TERM

sh "$repo_dir/tools/version.sh" check >/dev/null

mkdir -p "$tmp_dir/tools" "$tmp_dir/module/netbird"
cp "$repo_dir/tools/version.sh" "$tmp_dir/tools/version.sh"
cat > "$tmp_dir/VERSIONS" <<'EOF'
# comment
MODULE=2.3.4
NETBIRD=0.90.1
EOF
cat > "$tmp_dir/module/module.prop" <<'EOF'
id=magisk-netbird
name=Magisk NetBird
version=v1.0.0-0.1.0
versionCode=10000
minMagisk=20400
updateJson=https://example.invalid/update.json
EOF
printf 'official binary (currently v0.1.0); code-only\n' > "$tmp_dir/README.md"
printf '官方二进制（当前 v0.1.0）；仅代码更新\n' > "$tmp_dir/README.zh-CN.md"
printf '0.1.0\n' > "$tmp_dir/module/netbird/netbird.version"
cat > "$tmp_dir/CHANGELOG.md" <<'EOF'
# Changelog

## Unreleased
- New thing.

## v1.0.0 — NetBird v0.1.0
- Old thing.
EOF

if sh "$tmp_dir/tools/version.sh" check >/dev/null 2>&1; then
  echo "check unexpectedly passed before sync" >&2
  exit 1
fi
sh "$tmp_dir/tools/version.sh" sync >/dev/null
[ "$(sh "$tmp_dir/tools/version.sh" module-version)" = "2.3.4" ]
[ "$(sh "$tmp_dir/tools/version.sh" netbird-version)" = "0.90.1" ]
[ "$(sh "$tmp_dir/tools/version.sh" version-code)" = "20304" ]
[ "$(sh "$tmp_dir/tools/version.sh" display-version)" = "v2.3.4-0.90.1" ]
grep -qx 'version=v2.3.4-0.90.1' "$tmp_dir/module/module.prop"
grep -qx 'versionCode=20304' "$tmp_dir/module/module.prop"
grep -q 'currently v0.90.1' "$tmp_dir/README.md"
grep -q '当前 v0.90.1' "$tmp_dir/README.zh-CN.md"
[ "$(cat "$tmp_dir/module/netbird/netbird.version")" = "0.90.1" ]
[ "$(awk '/^## / { print; exit }' "$tmp_dir/CHANGELOG.md")" = "## v2.3.4 — NetBird v0.90.1" ]
if grep -q '^## Unreleased' "$tmp_dir/CHANGELOG.md"; then
  echo "Unreleased heading remained" >&2
  exit 1
fi
grep -q '^## v1.0.0 — NetBird v0.1.0' "$tmp_dir/CHANGELOG.md"
sh "$tmp_dir/tools/version.sh" check >/dev/null

sh "$tmp_dir/tools/version.sh" sync >/dev/null
[ "$(awk '/^## / { print; exit }' "$tmp_dir/CHANGELOG.md")" = "## v2.3.4 — NetBird v0.90.1" ]

sed 's/^## v2.3.4/## v2.2.2/' "$tmp_dir/CHANGELOG.md" > "$tmp_dir/CHANGELOG.bad"
mv "$tmp_dir/CHANGELOG.bad" "$tmp_dir/CHANGELOG.md"
if sh "$tmp_dir/tools/version.sh" sync >/dev/null 2>&1; then
  echo "sync accepted a mismatched changelog heading" >&2
  exit 1
fi
printf 'version protocol tests: ok\n'
