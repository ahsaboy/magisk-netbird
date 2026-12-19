#!/system/bin/sh

SKIPUNZIP=1
SKIPMOUNT=false

if [ "$BOOTMODE" != true ]; then
  ui_print "! Please install in Magisk Manager or KernelSU/APatch Manager"
  abort "! Install from recovery is not supported"
fi

NB_DIR="${NB_DIR:-/data/adb/netbird}"
NB_BIN_DIR="$NB_DIR/bin"
NB_SCRIPTS_DIR="$NB_DIR/scripts"
NB_RUN_DIR="$NB_DIR/run"
NB_CERT_DIR="$NB_DIR/certs"
NB_DEV_DIR="${NB_DEV_DIR:-/dev}"
NB_STAGE="$NB_DIR/.install.$$"

cleanup_install() {
  rm -rf "$NB_STAGE"
}
trap cleanup_install EXIT HUP INT TERM

case "$ARCH" in
  arm64)
    RELEASE_ARCH="arm64"
    BUNDLED_ARCH="arm64"
    UPDATE_KEY="arm64-v8a"
    ;;
  arm)
    RELEASE_ARCH="armv6"
    BUNDLED_ARCH="arm"
    UPDATE_KEY="armv7"
    ;;
  x64)
    RELEASE_ARCH="amd64"
    BUNDLED_ARCH="x86_64"
    UPDATE_KEY="x86_64"
    ;;
  *)
    abort "! Unsupported architecture: $ARCH"
    ;;
esac

ui_print "- Detected architecture: $ARCH"

# Fetch a URL into a file, preferring TLS verification. The insecure retry is
# only needed because Magisk's busybox wget often has no CA store available.
gh_fetch() {
  fetch_timeout="$1"
  fetch_out="$2"
  fetch_url="$3"
  rm -f "$fetch_out"
  if wget --timeout="$fetch_timeout" -qO "$fetch_out" "$fetch_url" 2>/dev/null && [ -s "$fetch_out" ]; then
    return 0
  fi
  rm -f "$fetch_out"
  if wget --no-check-certificate --timeout="$fetch_timeout" -qO "$fetch_out" "$fetch_url" 2>/dev/null && [ -s "$fetch_out" ]; then
    return 0
  fi
  rm -f "$fetch_out"
  return 1
}

valid_version() {
  case "${1:-}" in ''|*[!0-9.]*|*..*|.*|*.) return 1 ;; esac
  return 0
}

zip_netbird_version() {
  unzip -p "$ZIPFILE" netbird/netbird.version 2>/dev/null | tr -d ' \r\n'
}

installed_netbird_version() {
  [ -x "$NB_BIN_DIR/netbird" ] || return 1
  if [ -f "$NB_BIN_DIR/netbird.version" ]; then
    marker_version="$(tr -d ' \r\n' < "$NB_BIN_DIR/netbird.version" 2>/dev/null || true)"
    if valid_version "$marker_version"; then
      printf '%s\n' "$marker_version"
      return 0
    fi
  fi
  bin_version="$("$NB_BIN_DIR/netbird" version 2>/dev/null | head -n 1 | tr -d ' \r\n' || true)"
  if valid_version "$bin_version"; then
    printf '%s\n' "$bin_version"
    return 0
  fi
  return 1
}

# Public GitHub proxy prefixes tried when the official NetBird download fails.
# Mirrors are untrusted transports: every archive is still verified against the
# netbird/netbird_checksums.txt embedded in the module package.
NETBIRD_MIRROR_PREFIXES="
https://ghfast.top/
https://gh-proxy.com/
https://hk.gh-proxy.com/
https://ghproxy.net/
https://v4.gh-proxy.org/
https://gh-proxy.net/
https://moeyy.cn/gh-proxy/
https://ghproxy.homeboyc.cn/
"

mirror_fetch() {
  mirror_timeout="$1"
  mirror_out="$2"
  mirror_url="$3"
  rm -f "$mirror_out"
  if wget --no-check-certificate --timeout="$mirror_timeout" -qO "$mirror_out" "$mirror_url" 2>/dev/null && [ -s "$mirror_out" ]; then
    return 0
  fi
  rm -f "$mirror_out"
  return 1
}

# Uses globals from download_netbird: archive, expected_sha, extract_dir,
# download_version.
try_netbird_source() {
  source_url="$1"
  source_verified="$2"
  ui_print "- Downloading $archive"
  if [ "$source_verified" = 1 ]; then
    if ! gh_fetch 60 "$NB_STAGE/$archive" "$source_url"; then
      ui_print "! Download failed, trying next source"
      rm -f "$NB_STAGE/$archive"
      return 1
    fi
  else
    if ! mirror_fetch 20 "$NB_STAGE/$archive" "$source_url"; then
      ui_print "! Download failed, trying next source"
      rm -f "$NB_STAGE/$archive"
      return 1
    fi
  fi
  if [ ! -s "$NB_STAGE/$archive" ]; then
    ui_print "! Download failed, trying next source"
    rm -f "$NB_STAGE/$archive"
    return 1
  fi
  actual_sha="$(sha256sum "$NB_STAGE/$archive" | awk '{ print $1 }' | tr 'A-F' 'a-f')"
  if [ "$actual_sha" != "$expected_sha" ]; then
    ui_print "! SHA256 mismatch, trying next source"
    rm -f "$NB_STAGE/$archive"
    return 1
  fi
  rm -rf "$extract_dir"
  mkdir -p "$extract_dir" || return 1
  if tar -xzf "$NB_STAGE/$archive" -C "$extract_dir"; then
    found="$(find "$extract_dir" -type f -name netbird | head -n 1)"
    if [ -n "$found" ]; then
      mv -f "$found" "$NB_STAGE/bin/netbird" || return 1
      rm -rf "$extract_dir" "$NB_STAGE/$archive"
      ui_print "- Downloaded NetBird $download_version"
      return 0
    fi
  fi
  rm -rf "$extract_dir" "$NB_STAGE/$archive"
  return 1
}

download_netbird() {
  download_version="$1"
  valid_version "$download_version" || return 1
  archive="netbird_${download_version}_linux_${RELEASE_ARCH}.tar.gz"
  checksums="$(unzip -p "$ZIPFILE" netbird/netbird_checksums.txt 2>/dev/null || true)"
  expected_sha="$(printf '%s\n' "$checksums" | awk -v f="$archive" '$2 == f { print $1; exit }' | tr 'A-F' 'a-f')"
  case "$expected_sha" in ''|*[!0-9a-f]*) return 1 ;; esac
  [ "${#expected_sha}" -eq 64 ] || return 1
  command -v sha256sum >/dev/null 2>&1 || {
    ui_print "! sha256sum unavailable; cannot verify NetBird download"
    return 1
  }
  official_url="https://github.com/netbirdio/netbird/releases/download/v${download_version}/${archive}"
  extract_dir="$NB_STAGE/netbird-extract"

  if try_netbird_source "$official_url" 1; then
    return 0
  fi

  # Optional user mirrors: one prefix (https://mirror.example/) or template
  # containing {url} per line in /data/adb/netbird/mirrors.
  if [ -f "$NB_DIR/mirrors" ]; then
    while IFS= read -r mirror_line || [ -n "$mirror_line" ]; do
      mirror_line="$(printf '%s' "$mirror_line" | tr -d ' \r\t')"
      case "$mirror_line" in
        ''|'#'*) continue ;;
      esac
      case "$mirror_line" in
        *'{url}'*)
          mirror_before="${mirror_line%%\{url\}*}"
          mirror_after="${mirror_line#*\{url\}}"
          mirror_url="${mirror_before}${official_url}${mirror_after}"
          ;;
        *)
          case "$mirror_line" in
            */) ;;
            *) mirror_line="${mirror_line}/" ;;
          esac
          mirror_url="${mirror_line}${official_url}"
          ;;
      esac
      if try_netbird_source "$mirror_url" 0; then
        return 0
      fi
    done < "$NB_DIR/mirrors"
  fi

  for mirror_prefix in $NETBIRD_MIRROR_PREFIXES; do
    if try_netbird_source "${mirror_prefix}${official_url}" 0; then
      return 0
    fi
  done
  return 1
}

ui_print "- Extracting module files"
if [ -x "$NB_SCRIPTS_DIR/dns.sh" ]; then
  # DNS ownership state survives in $NB_DIR/dns-state, so the new scripts can
  # finish a cleanup that fails here.
  "$NB_SCRIPTS_DIR/dns.sh" suspend >/dev/null 2>&1 || ui_print "! DNS cleanup will be retried after install"
fi
# `update` is reserved by Magisk/KernelSU as the pending-update marker.
# Remove the legacy manifest directory before installing the renamed `updates` directory.
rm -rf "$MODPATH/update"
# update.json / updates/*.json are download-time manifests only (managers fetch
# the updateJson URL from module.prop); skip them so they never land in MODPATH.
unzip -qqo "$ZIPFILE" -x 'META-INF/*' 'netbird/*' 'update.json' 'updates/*' -d "$MODPATH"

# Per-arch update manifest: the Magisk app fetches this URL to show the
# "update available" banner (version/versionCode/zipUrl live in updates/*.json).
UPDATE_JSON_URL="https://cdn.jsdelivr.net/gh/ahsaboy/magisk-netbird@main/module/updates/update-${UPDATE_KEY}.json"
if [ -f "$MODPATH/module.prop" ]; then
  if grep -q '^updateJson=' "$MODPATH/module.prop"; then
    sed -i "s|^updateJson=.*|updateJson=${UPDATE_JSON_URL}|" "$MODPATH/module.prop"
  else
    printf 'updateJson=%s\n' "$UPDATE_JSON_URL" >> "$MODPATH/module.prop"
  fi
fi

DESIRED_VERSION="$(zip_netbird_version || true)"
if [ -n "$DESIRED_VERSION" ]; then
  valid_version "$DESIRED_VERSION" || abort "! Invalid NetBird version in package: $DESIRED_VERSION"
fi

mkdir -p "$NB_BIN_DIR" "$NB_SCRIPTS_DIR" "$NB_RUN_DIR" "$NB_CERT_DIR" "$MODPATH/system/bin"
rm -rf "$NB_STAGE"
mkdir -p "$NB_STAGE/scripts" "$NB_STAGE/bin" || abort "! Unable to create staging directory"
unzip -qqjo "$ZIPFILE" "netbird/scripts/*" -d "$NB_STAGE/scripts" || abort "! Unable to extract module scripts"
unzip -qqjo "$ZIPFILE" "netbird/settings.sh" -d "$NB_STAGE" 2>/dev/null || true
unzip -qqjo "$ZIPFILE" "netbird/netbird.env.example" -d "$NB_STAGE" 2>/dev/null || true
unzip -qqjo "$ZIPFILE" "netbird/bin/nb-dns-$BUNDLED_ARCH" -d "$NB_STAGE/bin" 2>/dev/null || true
[ -f "$NB_STAGE/scripts/netbird.service" ] || abort "! Module scripts are missing from the package"
[ -f "$NB_STAGE/settings.sh" ] || abort "! settings.sh is missing from the package"
if [ -f "$NB_STAGE/bin/nb-dns-$BUNDLED_ARCH" ]; then
  mv -f "$NB_STAGE/bin/nb-dns-$BUNDLED_ARCH" "$NB_STAGE/bin/nb-dns"
else
  ui_print "! No nb-dns helper for $BUNDLED_ARCH in package"
fi

# Bundled binary (full release): stage into the install dir and check for the
# FILE (device unzip returns rc=0 even when no member matched).
staged_binary=""
unzip -qqjo "$ZIPFILE" "netbird/bin/netbird-$BUNDLED_ARCH" -d "$NB_STAGE/bin" 2>/dev/null || true
if [ -f "$NB_STAGE/bin/netbird-$BUNDLED_ARCH" ]; then
  mv -f "$NB_STAGE/bin/netbird-$BUNDLED_ARCH" "$NB_STAGE/bin/netbird"
  staged_binary="$NB_STAGE/bin/netbird"
else
  unzip -qqjo "$ZIPFILE" "netbird/bin/netbird" -d "$NB_STAGE/bin" 2>/dev/null || true
  if [ -f "$NB_STAGE/bin/netbird" ]; then
    staged_binary="$NB_STAGE/bin/netbird"
  fi
fi

if [ -n "$staged_binary" ]; then
  ui_print "- Using bundled NetBird binary"
else
  [ -n "$DESIRED_VERSION" ] || abort "! Package has no NetBird binary or pinned NetBird version"
  current_version="$(installed_netbird_version || true)"
  if [ "$current_version" = "$DESIRED_VERSION" ]; then
    ui_print "- Keeping installed NetBird $current_version"
  else
    if [ -n "$current_version" ]; then
      ui_print "- Installed NetBird $current_version; downloading $DESIRED_VERSION"
    else
      ui_print "- NetBird $DESIRED_VERSION is not installed; downloading"
    fi
    download_netbird "$DESIRED_VERSION" || abort "! Unable to download and verify NetBird $DESIRED_VERSION for $ARCH"
    staged_binary="$NB_STAGE/bin/netbird"
  fi
fi

# Everything is staged and verified; apply it to the live installation now so
# a failed download/checksum never leaves scripts and binary out of sync.
for staged_script in "$NB_STAGE/scripts"/*; do
  [ -f "$staged_script" ] || continue
  mv -f "$staged_script" "$NB_SCRIPTS_DIR/${staged_script##*/}" || abort "! Unable to install module scripts"
done
mv -f "$NB_STAGE/settings.sh" "$NB_DIR/settings.sh" || abort "! Unable to install settings.sh"
if [ -f "$NB_STAGE/netbird.env.example" ]; then
  mv -f "$NB_STAGE/netbird.env.example" "$NB_DIR/netbird.env.example"
fi
if [ -f "$NB_STAGE/bin/nb-dns" ]; then
  rm -f "$NB_BIN_DIR/nb-dns"
  mv -f "$NB_STAGE/bin/nb-dns" "$NB_BIN_DIR/nb-dns" || abort "! Unable to install nb-dns helper"
fi
if [ -n "$staged_binary" ]; then
  rm -f "$NB_BIN_DIR/netbird"
  mv -f "$staged_binary" "$NB_BIN_DIR/netbird" || abort "! Unable to install NetBird binary"
fi
if [ -n "$DESIRED_VERSION" ]; then
  printf '%s\n' "$DESIRED_VERSION" > "$NB_BIN_DIR/netbird.version"
fi
echo "$MODPATH" > "$NB_DIR/module.path"

ln -sf "$NB_BIN_DIR/netbird" "$MODPATH/system/bin/netbird"
ln -sf "$NB_SCRIPTS_DIR/netbird.service" "$MODPATH/system/bin/netbird.service"

ui_print "- Setting permissions"
set_perm_recursive "$NB_BIN_DIR" 0 0 0755 0755 "u:object_r:system_file:s0"
set_perm_recursive "$NB_SCRIPTS_DIR" 0 0 0755 0755 "u:object_r:system_file:s0"
set_perm_recursive "$MODPATH/system/bin" 0 0 0755 0755 "u:object_r:system_file:s0"
set_perm "$MODPATH/service.sh" 0 0 0755 "u:object_r:system_file:s0"
if [ -f "$MODPATH/action.sh" ]; then
  set_perm "$MODPATH/action.sh" 0 0 0755 "u:object_r:system_file:s0"
fi

ui_print "- Starting NetBird service in background"
"$NB_SCRIPTS_DIR/start.sh" postinstall >/dev/null 2>&1 &

ln -sf "$NB_BIN_DIR/netbird" "$NB_DEV_DIR/netbird"
ln -sf "$NB_SCRIPTS_DIR/netbird.service" "$NB_DEV_DIR/netbird.service"

ui_print "-----------------------------------------------------------"
ui_print " NetBird commands"
ui_print "-----------------------------------------------------------"
ui_print " Before reboot:"
ui_print "   su -c '/dev/netbird.service up --setup-key <KEY> --management-url <URL>'"
ui_print "   su -c '/dev/netbird.service status'"
ui_print " After reboot:"
ui_print "   su -c 'netbird.service up --setup-key <KEY> --management-url <URL>'"
ui_print "   su -c 'netbird.service status'"
ui_print " DNS management is disabled by default with --disable-dns."
ui_print " Optional Android DNS interception: netbird.service dns on"
ui_print " Tip: prefer --setup-key-file <path> over --setup-key to keep the key"
ui_print "      out of shell history and 'ps' output."
