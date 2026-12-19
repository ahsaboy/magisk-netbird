#!/bin/sh
# Version helper: VERSIONS is the single source of truth.
#   sh tools/version.sh sync           update all derived files
#   sh tools/version.sh check          verify derived files match VERSIONS
#   sh tools/version.sh show           print resolved versions
#   sh tools/version.sh module-version | netbird-version | version-code | display-version
set -eu

repo_dir=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
sources="$repo_dir/VERSIONS"

fail() {
  echo "version.sh: $*" >&2
  exit 1
}

load_sources() {
  [ -f "$sources" ] || fail "missing $sources"
  MODULE_VERSION=""
  NETBIRD_VERSION=""
  while IFS= read -r line || [ -n "$line" ]; do
    line=$(printf '%s' "$line" | tr -d '\r')
    case "$line" in
      '' | '#'*) continue ;;
      MODULE=*) MODULE_VERSION="${line#MODULE=}" ;;
      NETBIRD=*) NETBIRD_VERSION="${line#NETBIRD=}" ;;
      *) fail "unexpected line in VERSIONS: $line" ;;
    esac
  done < "$sources"

  [ -n "$MODULE_VERSION" ] || fail "MODULE is missing in VERSIONS"
  [ -n "$NETBIRD_VERSION" ] || fail "NETBIRD is missing in VERSIONS"
  case "$MODULE_VERSION" in
    *.*.*.*|*..*|.*|*.) fail "invalid MODULE version: $MODULE_VERSION" ;;
    *.*.*) ;;
    *) fail "MODULE version must be X.Y.Z: $MODULE_VERSION" ;;
  esac
  case "$MODULE_VERSION" in
    *[!0-9.]*) fail "invalid MODULE version: $MODULE_VERSION" ;;
  esac
  module_maj="${MODULE_VERSION%%.*}"
  module_rest="${MODULE_VERSION#*.}"
  module_min="${module_rest%%.*}"
  module_patch="${module_rest#*.}"
  case "$module_maj$module_min$module_patch" in
    ''|*[!0-9]*) fail "invalid MODULE version: $MODULE_VERSION" ;;
  esac
  module_maj_num=$(printf '%s' "$module_maj" | sed 's/^0*//')
  module_min_num=$(printf '%s' "$module_min" | sed 's/^0*//')
  module_patch_num=$(printf '%s' "$module_patch" | sed 's/^0*//')
  module_maj_num=${module_maj_num:-0}
  module_min_num=${module_min_num:-0}
  module_patch_num=${module_patch_num:-0}
  [ "$module_min_num" -le 99 ] && [ "$module_patch_num" -le 99 ] ||
    fail "MODULE minor/patch must be 0-99: $MODULE_VERSION"
  VERSION_CODE=$((module_maj_num * 10000 + module_min_num * 100 + module_patch_num))

  case "$NETBIRD_VERSION" in
    ''|*[!0-9.]*|*..*|.*|*.) fail "invalid NETBIRD version: $NETBIRD_VERSION" ;;
  esac

  DISPLAY_VERSION="v${MODULE_VERSION}-${NETBIRD_VERSION}"
  CHANGELOG_HEADING="## v${MODULE_VERSION} — NetBird v${NETBIRD_VERSION}"
}

sed_edit() {
  edit_file="$1"
  shift
  edit_tmp="$edit_file.tmp.$$"
  if ! sed "$@" "$edit_file" > "$edit_tmp"; then
    rm -f "$edit_tmp"
    fail "failed to edit $edit_file"
  fi
  mv -f "$edit_tmp" "$edit_file"
}

check_synced() {
  prop="$repo_dir/module/module.prop"
  [ -f "$prop" ] || fail "missing module/module.prop"
  grep -qx "version=${DISPLAY_VERSION}" "$prop" ||
    fail "module/module.prop version is not ${DISPLAY_VERSION}; run: sh tools/version.sh sync"
  grep -qx "versionCode=${VERSION_CODE}" "$prop" ||
    fail "module/module.prop versionCode is not ${VERSION_CODE}; run: sh tools/version.sh sync"

  readme="$repo_dir/README.md"
  [ -f "$readme" ] || fail "missing README.md"
  grep -q "currently v${NETBIRD_VERSION}" "$readme" ||
    fail "README.md NetBird version is not v${NETBIRD_VERSION}; run: sh tools/version.sh sync"

  readme_zh="$repo_dir/README.zh-CN.md"
  [ -f "$readme_zh" ] || fail "missing README.zh-CN.md"
  grep -q "当前 v${NETBIRD_VERSION}" "$readme_zh" ||
    fail "README.zh-CN.md NetBird version is not v${NETBIRD_VERSION}; run: sh tools/version.sh sync"

  version_file="$repo_dir/module/netbird/netbird.version"
  [ -f "$version_file" ] || fail "missing module/netbird/netbird.version"
  [ "$(tr -d ' \r\n' < "$version_file")" = "$NETBIRD_VERSION" ] ||
    fail "module/netbird/netbird.version is not ${NETBIRD_VERSION}; run: sh tools/version.sh sync"

  changelog="$repo_dir/CHANGELOG.md"
  [ -f "$changelog" ] || fail "missing CHANGELOG.md"
  first_heading=$(awk '/^## / { print; exit }' "$changelog")
  [ "$first_heading" = "$CHANGELOG_HEADING" ] ||
    fail "CHANGELOG.md top heading is '$first_heading'; expected '$CHANGELOG_HEADING'; run: sh tools/version.sh sync"
}

sync_all() {
  load_sources

  prop="$repo_dir/module/module.prop"
  [ -f "$prop" ] || fail "missing module/module.prop"
  sed_edit "$prop" \
    -e "s|^version=.*|version=${DISPLAY_VERSION}|" \
    -e "s|^versionCode=.*|versionCode=${VERSION_CODE}|"

  readme="$repo_dir/README.md"
  [ -f "$readme" ] || fail "missing README.md"
  sed_edit "$readme" -e "s/currently v[0-9][0-9.]*/currently v${NETBIRD_VERSION}/"

  readme_zh="$repo_dir/README.zh-CN.md"
  [ -f "$readme_zh" ] || fail "missing README.zh-CN.md"
  sed_edit "$readme_zh" -e "s/当前 v[0-9][0-9.]*/当前 v${NETBIRD_VERSION}/"

  mkdir -p "$repo_dir/module/netbird"
  printf '%s\n' "$NETBIRD_VERSION" > "$repo_dir/module/netbird/netbird.version"

  changelog="$repo_dir/CHANGELOG.md"
  [ -f "$changelog" ] || fail "missing CHANGELOG.md"
  first_heading=$(awk '/^## / { print; exit }' "$changelog")
  if [ "$first_heading" = "## Unreleased" ]; then
    changelog_tmp="$changelog.tmp.$$"
    if ! awk -v heading="$CHANGELOG_HEADING" '
      !replaced && $0 == "## Unreleased" { print heading; replaced = 1; next }
      { print }
    ' "$changelog" > "$changelog_tmp"; then
      rm -f "$changelog_tmp"
      fail "failed to update CHANGELOG.md"
    fi
    mv -f "$changelog_tmp" "$changelog"
  fi

  check_synced
}

load_sources

case "${1:-sync}" in
  sync)
    sync_all
    echo "Synced versions: ${DISPLAY_VERSION} (versionCode ${VERSION_CODE})"
    ;;
  check)
    check_synced
    echo "Versions in sync: ${DISPLAY_VERSION} (versionCode ${VERSION_CODE})"
    ;;
  show)
    echo "MODULE_VERSION=${MODULE_VERSION}"
    echo "NETBIRD_VERSION=${NETBIRD_VERSION}"
    echo "VERSION_CODE=${VERSION_CODE}"
    echo "DISPLAY_VERSION=${DISPLAY_VERSION}"
    ;;
  module-version) printf '%s\n' "${MODULE_VERSION}" ;;
  netbird-version) printf '%s\n' "${NETBIRD_VERSION}" ;;
  version-code) printf '%s\n' "${VERSION_CODE}" ;;
  display-version) printf '%s\n' "${DISPLAY_VERSION}" ;;
  *)
    echo "usage: version.sh {sync|check|show|module-version|netbird-version|version-code|display-version}" >&2
    exit 2
    ;;
esac
