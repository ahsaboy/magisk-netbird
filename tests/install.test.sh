#!/bin/sh
set -eu

repo_dir=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
tmp_dir=$(mktemp -d)
trap 'rm -rf "$tmp_dir"' EXIT HUP INT TERM

PYTHON_BIN="${PYTHON:-}"
if [ -z "$PYTHON_BIN" ]; then
  if command -v python3 >/dev/null 2>&1; then
    PYTHON_BIN=python3
  elif command -v python >/dev/null 2>&1; then
    PYTHON_BIN=python
  else
    echo "python is required for install tests" >&2
    exit 2
  fi
fi

mkdir -p "$tmp_dir/bin"

cat > "$tmp_dir/fake_unzip.py" <<'PY'
import fnmatch
import os
import sys
import zipfile


def main():
    args = sys.argv[1:]
    print_mode = False
    junk = False
    dest = "."
    zip_path = None
    patterns = []
    excludes = []
    mode = "include"
    i = 0
    while i < len(args):
        arg = args[i]
        if arg == "-d":
            dest = args[i + 1]
            i += 2
            continue
        if arg == "-x":
            mode = "exclude"
            i += 1
            continue
        if arg.startswith("-") and len(arg) > 1:
            flags = arg[1:]
            if "p" in flags:
                print_mode = True
            if "j" in flags:
                junk = True
            i += 1
            continue
        if zip_path is None:
            zip_path = arg
            i += 1
            continue
        if mode == "exclude":
            excludes.append(arg)
        else:
            patterns.append(arg)
        i += 1
    if not zip_path or not os.path.isfile(zip_path):
        return 1
    with zipfile.ZipFile(zip_path) as archive:
        names = [name for name in archive.namelist() if not name.endswith("/")]
        matches = []
        for name in names:
            if any(fnmatch.fnmatch(name, pattern) for pattern in excludes):
                continue
            if patterns and not any(fnmatch.fnmatch(name, pattern) for pattern in patterns):
                continue
            matches.append(name)
        if print_mode:
            if not matches:
                return 1
            sys.stdout.buffer.write(archive.read(matches[0]))
            return 0
        if patterns and not matches:
            return 1
        for name in matches:
            target = os.path.basename(name) if junk else name
            out = os.path.join(dest, target)
            parent = os.path.dirname(out)
            if parent:
                os.makedirs(parent, exist_ok=True)
            with open(out, "wb") as handle:
                handle.write(archive.read(name))
            if name.startswith("netbird/scripts/") or "/bin/" in name:
                try:
                    os.chmod(out, 0o755)
                except OSError:
                    pass
        return 0


if __name__ == "__main__":
    sys.exit(main())
PY

cat > "$tmp_dir/pack.py" <<'PY'
import os
import sys
import zipfile

src, out = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as archive:
    for root, dirs, files in os.walk(src):
        dirs.sort()
        for name in sorted(files):
            full = os.path.join(root, name)
            arc = os.path.relpath(full, src).replace(os.sep, "/")
            archive.write(full, arc)
PY

export PYTHON_BIN
export FAKE_UNZIP_PY="$tmp_dir/fake_unzip.py"
export FAKE_PACK_PY="$tmp_dir/pack.py"

cat > "$tmp_dir/bin/unzip" <<'SH'
#!/bin/sh
exec "$PYTHON_BIN" "$FAKE_UNZIP_PY" "$@"
SH
chmod +x "$tmp_dir/bin/unzip"

cat > "$tmp_dir/bin/wget" <<'SH'
#!/bin/sh
out=""
url=""
next_out=0
for arg in "$@"; do
  case "$arg" in
    --*) ;;
    -qO)
      next_out=1
      ;;
    -*)
      case "$arg" in
        -qO*) out="${arg#-qO}" ;;
      esac
      ;;
    *)
      if [ "$next_out" = 1 ]; then
        out="$arg"
        next_out=0
      else
        url="$arg"
      fi
      ;;
  esac
done
if [ -n "${FAKE_WGET_LOG:-}" ]; then
  printf '%s\n' "$url" >> "$FAKE_WGET_LOG"
fi
if [ -n "${FAKE_WGET_MATCH:-}" ]; then
  case "$url" in
    *"$FAKE_WGET_MATCH"*) ;;
    *) exit 1 ;;
  esac
fi
if [ "${FAKE_WGET_FAIL:-0}" = 1 ]; then
  exit 1
fi
if [ -n "${FAKE_WGET_SOURCE:-}" ] && [ -f "$FAKE_WGET_SOURCE" ] && [ -n "$out" ]; then
  cp "$FAKE_WGET_SOURCE" "$out"
  exit 0
fi
exit 1
SH
chmod +x "$tmp_dir/bin/wget"

cat > "$tmp_dir/run_customize.sh" <<'SH'
#!/bin/sh
ui_print() { printf '%s\n' "$*"; }
abort() { printf 'ABORT: %s\n' "$*" >&2; exit 1; }
set_perm() { :; }
set_perm_recursive() { :; }
SKIPUNZIP=1
BOOTMODE=true
ARCH="${TEST_ARCH:-arm64}"
MODPATH="$TEST_MODPATH"
TMPDIR="$TEST_TMPDIR"
ZIPFILE="$TEST_ZIPFILE"
. "$TEST_CUSTOMIZE"
SH
chmod +x "$tmp_dir/run_customize.sh"

PATH="$tmp_dir/bin:$PATH"
export PATH

fail() {
  echo "install tests FAILED: $*" >&2
  exit 1
}

assert_contains() {
  grep -F "$2" "$1" >/dev/null 2>&1 || fail "expected '$2' in $1"
}

assert_not_exists() {
  [ ! -e "$1" ] || fail "expected $1 not to exist"
}

setup_case() {
  case_dir="$tmp_dir/$1"
  rm -rf "$case_dir"
  mkdir -p "$case_dir/dev" "$case_dir/tmp" "$case_dir/mp"
  export NB_DIR="$case_dir/nb"
  export NB_DEV_DIR="$case_dir/dev"
  export TEST_ARCH="${TEST_ARCH:-arm64}"
  export TEST_MODPATH="$case_dir/mp"
  export TEST_TMPDIR="$case_dir/tmp"
  export TEST_CUSTOMIZE="$repo_dir/module/customize.sh"
  export FAKE_WGET_LOG="$case_dir/wget.log"
  unset FAKE_WGET_FAIL FAKE_WGET_SOURCE FAKE_WGET_MATCH || true
}

run_customize() {
  sh "$tmp_dir/run_customize.sh"
}

build_download_archive() {
  version="$1"
  release_arch="$2"
  out="$3"
  label="$4"
  dir="$tmp_dir/archive-${release_arch}"
  rm -rf "$dir"
  mkdir -p "$dir"
  cat > "$dir/netbird" <<EOF
#!/bin/sh
if [ "\$1" = "version" ]; then echo $version; exit 0; fi
echo $label
EOF
  chmod +x "$dir/netbird"
  tar -czf "$out" -C "$dir" netbird
}

write_checksums() {
  archive="$1"
  release_arch="$2"
  version="$3"
  out="$4"
  sha="$(sha256sum "$archive" | awk '{ print $1 }')"
  printf '%s  netbird_%s_linux_%s.tar.gz\n' "$sha" "$version" "$release_arch" > "$out"
}

make_module_zip() {
  out="$1"
  version="$2"
  bundled_arch="$3"
  with_binary="$4"
  checksums="$5"
  root="$tmp_dir/ziproot"
  rm -rf "$root"
  mkdir -p "$root/netbird/scripts" "$root/netbird/bin"
  cat > "$root/module.prop" <<EOF
id=magisk-netbird
name=Magisk NetBird
version=v9.9.9-$version
versionCode=91000
minMagisk=20400
author=ahsaboy
description=install test
updateJson=https://cdn.jsdelivr.net/gh/ahsaboy/magisk-netbird@main/module/updates/update-arm64-v8a.json
EOF
  printf '#!/system/bin/sh\n# service\n' > "$root/service.sh"
  printf '#!/system/bin/sh\n# action\n' > "$root/action.sh"
  cat > "$root/netbird/scripts/netbird.service" <<EOF
#!/system/bin/sh
echo service $version
EOF
  printf '#!/bin/sh\nexit 0\n' > "$root/netbird/scripts/start.sh"
  printf '#!/bin/sh\nexit 0\n' > "$root/netbird/scripts/dns.sh"
  printf '# settings %s\n' "$version" > "$root/netbird/settings.sh"
  printf '# env example\n' > "$root/netbird/netbird.env.example"
  printf 'nb-dns %s %s\n' "$version" "$bundled_arch" > "$root/netbird/bin/nb-dns-$bundled_arch"
  printf '%s\n' "$version" > "$root/netbird/netbird.version"
  if [ -n "$checksums" ] && [ -f "$checksums" ]; then
    cp "$checksums" "$root/netbird/netbird_checksums.txt"
  fi
  if [ "$with_binary" = 1 ]; then
    printf 'BUNDLED-%s-%s\n' "$version" "$bundled_arch" > "$root/netbird/bin/netbird-$bundled_arch"
  fi
  "$PYTHON_BIN" "$FAKE_PACK_PY" "$root" "$out"
}

no_stage_left_behind() {
  if find "$NB_DIR" -maxdepth 1 -name '.install.*' 2>/dev/null | grep -q .; then
    fail "staging directory was left behind"
  fi
}

version=1.2.3
release_arch=arm64
downloaded_archive="$tmp_dir/netbird_${version}_linux_${release_arch}.tar.gz"
build_download_archive "$version" "$release_arch" "$downloaded_archive" "DOWNLOADED-$version"
checksums="$tmp_dir/checksums-arm64.txt"
write_checksums "$downloaded_archive" "$release_arch" "$version" "$checksums"
checksum_name="netbird_${version}_linux_${release_arch}.tar.gz"
thin_zip="$tmp_dir/thin-arm64.zip"
make_module_zip "$thin_zip" "$version" arm64 0 "$checksums"
full_zip="$tmp_dir/full-arm64.zip"
make_module_zip "$full_zip" "$version" arm64 1 "$checksums"

# 1. Thin package keeps a matching installed binary (detected via netbird version).
setup_case keep
mkdir -p "$NB_DIR/bin" "$NB_DIR/scripts"
cat > "$NB_DIR/bin/netbird" <<EOF
#!/bin/sh
if [ "\$1" = "version" ]; then echo $version; exit 0; fi
exit 1
EOF
printf 'EXISTING-BINARY\n' >> "$NB_DIR/bin/netbird"
chmod +x "$NB_DIR/bin/netbird"
printf 'OLD-SERVICE\n' > "$NB_DIR/scripts/netbird.service"
printf 'OLD-SETTINGS\n' > "$NB_DIR/settings.sh"
export TEST_ZIPFILE="$thin_zip"
export FAKE_WGET_FAIL=1
run_customize > "$case_dir/out.log" 2>&1 || { cat "$case_dir/out.log" >&2; fail "thin keep run failed"; }
grep -F 'EXISTING-BINARY' "$NB_DIR/bin/netbird" >/dev/null || fail "matching binary was replaced"
[ "$(cat "$NB_DIR/bin/netbird.version")" = "$version" ] || fail "version marker not written"
assert_contains "$NB_DIR/scripts/netbird.service" "service $version"
assert_contains "$NB_DIR/settings.sh" "settings $version"
assert_contains "$NB_DIR/bin/nb-dns" "nb-dns $version arm64"
assert_not_exists "$FAKE_WGET_LOG"
assert_contains "$TEST_MODPATH/module.prop" "update-arm64-v8a.json"
no_stage_left_behind

# 1b. The version marker avoids executing the installed binary on later updates.
cat > "$NB_DIR/bin/netbird" <<'EOF'
#!/bin/sh
echo BROKEN-EXISTING
exit 1
EOF
chmod +x "$NB_DIR/bin/netbird"
run_customize > "$case_dir/out2.log" 2>&1 || { cat "$case_dir/out2.log" >&2; fail "thin keep marker run failed"; }
assert_contains "$NB_DIR/bin/netbird" "BROKEN-EXISTING"
assert_not_exists "$FAKE_WGET_LOG"
no_stage_left_behind

# 2. Thin package downloads the pinned binary for a fresh install (checksum verified).
setup_case download
export TEST_ZIPFILE="$thin_zip"
export FAKE_WGET_SOURCE="$downloaded_archive"
run_customize > "$case_dir/out.log" 2>&1 || { cat "$case_dir/out.log" >&2; fail "thin download run failed"; }
assert_contains "$NB_DIR/bin/netbird" "DOWNLOADED-$version"
[ "$(cat "$NB_DIR/bin/netbird.version")" = "$version" ] || fail "downloaded version marker not written"
assert_contains "$FAKE_WGET_LOG" "netbirdio/netbird/releases/download/v$version/$checksum_name"
assert_contains "$NB_DIR/scripts/netbird.service" "service $version"
no_stage_left_behind

# 2b. Thin package replaces a mismatched installed binary.
setup_case mismatch
mkdir -p "$NB_DIR/bin" "$NB_DIR/scripts"
cat > "$NB_DIR/bin/netbird" <<'EOF'
#!/bin/sh
if [ "$1" = "version" ]; then echo 1.1.1; exit 0; fi
exit 1
EOF
chmod +x "$NB_DIR/bin/netbird"
printf 'OLD-SERVICE\n' > "$NB_DIR/scripts/netbird.service"
export TEST_ZIPFILE="$thin_zip"
export FAKE_WGET_SOURCE="$downloaded_archive"
run_customize > "$case_dir/out.log" 2>&1 || { cat "$case_dir/out.log" >&2; fail "thin mismatch run failed"; }
assert_contains "$NB_DIR/bin/netbird" "DOWNLOADED-$version"
[ "$(cat "$NB_DIR/bin/netbird.version")" = "$version" ] || fail "mismatched download marker not written"
assert_contains "$NB_DIR/scripts/netbird.service" "service $version"
no_stage_left_behind

# 2c. Thin package falls back to a public mirror when the official download fails.
setup_case mirror
mkdir -p "$NB_DIR"
printf '%s\n' "https://my-mirror.example/{url}" > "$NB_DIR/mirrors"
export TEST_ZIPFILE="$thin_zip"
export FAKE_WGET_MATCH="https://my-mirror.example/"
export FAKE_WGET_SOURCE="$downloaded_archive"
run_customize > "$case_dir/out.log" 2>&1 || { cat "$case_dir/out.log" >&2; fail "custom mirror run failed"; }
assert_contains "$NB_DIR/bin/netbird" "DOWNLOADED-$version"
assert_contains "$FAKE_WGET_LOG" "https://github.com/netbirdio/netbird/releases/download/v$version/$checksum_name"
assert_contains "$FAKE_WGET_LOG" "https://my-mirror.example/https://github.com/netbirdio/netbird/releases/download/v$version/$checksum_name"
no_stage_left_behind

# 2d. Built-in public mirrors are tried in order when the official source fails.
setup_case builtinmirror
mkdir -p "$NB_DIR"
printf '%s\n' "https://unreachable.example/" "https://my-mirror.example/{url}" > "$NB_DIR/mirrors"
export TEST_ZIPFILE="$thin_zip"
export FAKE_WGET_MATCH="https://ghfast.top/"
export FAKE_WGET_SOURCE="$downloaded_archive"
run_customize > "$case_dir/out.log" 2>&1 || { cat "$case_dir/out.log" >&2; fail "builtin mirror run failed"; }
assert_contains "$NB_DIR/bin/netbird" "DOWNLOADED-$version"
assert_contains "$FAKE_WGET_LOG" "https://unreachable.example/https://github.com/netbirdio/netbird/releases/download/v$version/$checksum_name"
assert_contains "$FAKE_WGET_LOG" "https://ghfast.top/https://github.com/netbirdio/netbird/releases/download/v$version/$checksum_name"
no_stage_left_behind

# 2e. Prefix-style custom mirrors get a trailing slash and are tried before built-ins.
setup_case prefixmirror
mkdir -p "$NB_DIR"
printf '%s\n' "https://my-prefix.example" > "$NB_DIR/mirrors"
export TEST_ZIPFILE="$thin_zip"
export FAKE_WGET_MATCH="https://my-prefix.example/"
export FAKE_WGET_SOURCE="$downloaded_archive"
run_customize > "$case_dir/out.log" 2>&1 || { cat "$case_dir/out.log" >&2; fail "prefix mirror run failed"; }
assert_contains "$NB_DIR/bin/netbird" "DOWNLOADED-$version"
assert_contains "$FAKE_WGET_LOG" "https://my-prefix.example/https://github.com/netbirdio/netbird/releases/download/v$version/$checksum_name"
assert_contains "$case_dir/out.log" "Downloaded NetBird $version"
no_stage_left_behind

# 3. A checksum mismatch aborts before touching the live installation.
setup_case badsum
mkdir -p "$NB_DIR/bin" "$NB_DIR/scripts"
cat > "$NB_DIR/bin/netbird" <<'EOF'
#!/bin/sh
if [ "$1" = "version" ]; then echo 1.1.1; exit 0; fi
exit 1
EOF
chmod +x "$NB_DIR/bin/netbird"
printf 'OLD-SERVICE\n' > "$NB_DIR/scripts/netbird.service"
printf 'OLD-SETTINGS\n' > "$NB_DIR/settings.sh"
printf 'not the archive\n' > "$case_dir/wrong.tar.gz"
export TEST_ZIPFILE="$thin_zip"
export FAKE_WGET_SOURCE="$case_dir/wrong.tar.gz"
if run_customize > "$case_dir/out.log" 2>&1; then
  cat "$case_dir/out.log" >&2
  fail "bad checksum unexpectedly succeeded"
fi
assert_contains "$case_dir/out.log" "SHA256 mismatch"
assert_contains "$NB_DIR/bin/netbird" "echo 1.1.1"
assert_contains "$NB_DIR/scripts/netbird.service" "OLD-SERVICE"
assert_contains "$NB_DIR/settings.sh" "OLD-SETTINGS"
assert_not_exists "$NB_DIR/bin/netbird.version"
assert_not_exists "$NB_DIR/module.path"
no_stage_left_behind

# 4. Full package installs the bundled binary without downloading.
setup_case bundled
mkdir -p "$NB_DIR/bin"
printf '#!/bin/sh\nif [ "\$1" = version ]; then echo 1.1.1; fi\n' > "$NB_DIR/bin/netbird"
chmod +x "$NB_DIR/bin/netbird"
export TEST_ZIPFILE="$full_zip"
export FAKE_WGET_FAIL=1
run_customize > "$case_dir/out.log" 2>&1 || { cat "$case_dir/out.log" >&2; fail "full bundle run failed"; }
assert_contains "$NB_DIR/bin/netbird" "BUNDLED-$version-arm64"
[ "$(cat "$NB_DIR/bin/netbird.version")" = "$version" ] || fail "bundled version marker not written"
assert_not_exists "$FAKE_WGET_LOG"
no_stage_left_behind

# 4b. x86_64 mapping uses the x86_64 helper and bundled binary names.
setup_case x64
x64_zip="$tmp_dir/full-x86_64.zip"
make_module_zip "$x64_zip" "$version" x86_64 1 "$checksums"
export TEST_ARCH=x64
export TEST_ZIPFILE="$x64_zip"
export FAKE_WGET_FAIL=1
run_customize > "$case_dir/out.log" 2>&1 || { cat "$case_dir/out.log" >&2; fail "x64 full run failed"; }
assert_contains "$NB_DIR/bin/netbird" "BUNDLED-$version-x86_64"
assert_contains "$NB_DIR/bin/nb-dns" "nb-dns $version x86_64"
assert_contains "$TEST_MODPATH/module.prop" "update-x86_64.json"
no_stage_left_behind

printf 'install tests: ok\n'
