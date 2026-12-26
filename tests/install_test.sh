#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

ARCHIVE="$TMP_DIR/copilot-linux-x64.tar.gz"
mkdir -p "$TMP_DIR/package"
cat > "$TMP_DIR/package/copilot" <<'EOF'
#!/usr/bin/env bash
echo "Copilot test binary"
EOF
chmod +x "$TMP_DIR/package/copilot"
tar -czf "$ARCHIVE" -C "$TMP_DIR/package" copilot
CHECKSUM="$(sha256sum "$ARCHIVE" | awk '{print $1}')"
printf 'not a tarball\n' > "$TMP_DIR/invalid.tar.gz"
INVALID_CHECKSUM="$(sha256sum "$TMP_DIR/invalid.tar.gz" | awk '{print $1}')"
mkdir -p "$TMP_DIR/package-without-binary"
tar -czf "$TMP_DIR/copilot-without-binary.tar.gz" -C "$TMP_DIR/package-without-binary" .
MISSING_BINARY_CHECKSUM="$(sha256sum "$TMP_DIR/copilot-without-binary.tar.gz" | awk '{print $1}')"

tar -czf "$TMP_DIR/traversal.tar.gz" -C "$TMP_DIR/package" --transform='s,^,../,' copilot
TRAVERSAL_CHECKSUM="$(sha256sum "$TMP_DIR/traversal.tar.gz" | awk '{print $1}')"

mkdir -p "$TMP_DIR/symlink-package"
ln -s /tmp/copilot "$TMP_DIR/symlink-package/copilot"
tar -czf "$TMP_DIR/symlink.tar.gz" -C "$TMP_DIR/symlink-package" copilot
SYMLINK_CHECKSUM="$(sha256sum "$TMP_DIR/symlink.tar.gz" | awk '{print $1}')"

MOCK_BIN="$TMP_DIR/bin"
mkdir -p "$MOCK_BIN"
cat > "$MOCK_BIN/uname" <<'EOF'
#!/usr/bin/env bash
if [ "${1:-}" = "-s" ]; then
  echo "${TEST_UNAME_SYSTEM:-Linux}"
elif [ "${1:-}" = "-m" ]; then
  echo "${TEST_UNAME_MACHINE:-x86_64}"
fi
EOF
chmod +x "$MOCK_BIN/uname"

cat > "$MOCK_BIN/mktemp" <<'EOF'
#!/usr/bin/env bash
temporary_directory="$(/usr/bin/mktemp "$@")"
printf '%s\n' "$temporary_directory" >> "$TEST_TMP_DIRS_FILE"
echo "$temporary_directory"
EOF
chmod +x "$MOCK_BIN/mktemp"

cat > "$MOCK_BIN/sha256sum" <<'EOF'
#!/usr/bin/env bash
if [ "${TEST_MISSING_SHA_TOOLS:-false}" = true ]; then
  exit 127
fi
exec /usr/bin/sha256sum "$@"
EOF
chmod +x "$MOCK_BIN/sha256sum"

cat > "$MOCK_BIN/shasum" <<'EOF'
#!/usr/bin/env bash
if [ "${TEST_MISSING_SHA_TOOLS:-false}" = true ]; then
  exit 127
fi
exec /usr/bin/shasum "$@"
EOF
chmod +x "$MOCK_BIN/shasum"

cat > "$MOCK_BIN/mkdir" <<'EOF'
#!/usr/bin/env bash
if [ "${TEST_FAIL_MKDIR:-false}" = true ]; then
  echo "Simulated permission failure" >&2
  exit 1
fi
exec /usr/bin/mkdir "$@"
EOF
chmod +x "$MOCK_BIN/mkdir"

cat > "$MOCK_BIN/curl" <<'EOF'
#!/usr/bin/env bash
set -e
if [ "${TEST_USE_WGET:-false}" = true ]; then
  exit 127
fi
url=""
output=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    -*)
      if [ "$1" = "-o" ]; then
        shift
        output="$1"
      fi
      ;;
    http://*|https://*)
      url="$1"
      ;;
  esac
  shift
done

if [[ "$url" == */SHA256SUMS.txt ]]; then
  if [ "${TEST_FAIL_CHECKSUM_DOWNLOAD:-false}" = true ]; then
    echo "Simulated checksum download failure" >&2
    exit 22
  fi
  if [ "${TEST_INVALID_TARBALL:-false}" = true ]; then
    checksum="$TEST_INVALID_CHECKSUM"
  elif [ "${TEST_MISSING_BINARY:-false}" = true ]; then
    checksum="$TEST_MISSING_BINARY_CHECKSUM"
  elif [ "${TEST_TRAVERSAL_ARCHIVE:-false}" = true ]; then
    checksum="$TEST_TRAVERSAL_CHECKSUM"
  elif [ "${TEST_SYMLINK_ARCHIVE:-false}" = true ]; then
    checksum="$TEST_SYMLINK_CHECKSUM"
  else
    checksum="${TEST_CHECKSUM_OVERRIDE:-$TEST_CHECKSUM}"
  fi
  printf '%s  %s\n' "$checksum" \
    "${TEST_CHECKSUM_FILE_NAME:-$TEST_TARBALL_NAME}" > "$output"
elif [ "${TEST_FAIL_DOWNLOAD:-false}" = true ]; then
  echo "Simulated download failure" >&2
  exit 22
else
  if [ "${TEST_INVALID_TARBALL:-false}" = true ]; then
    cp "$TEST_INVALID_ARCHIVE" "$output"
  elif [ "${TEST_MISSING_BINARY:-false}" = true ]; then
    cp "$TEST_MISSING_BINARY_ARCHIVE" "$output"
  elif [ "${TEST_TRAVERSAL_ARCHIVE:-false}" = true ]; then
    cp "$TEST_TRAVERSAL_TARBALL" "$output"
  elif [ "${TEST_SYMLINK_ARCHIVE:-false}" = true ]; then
    cp "$TEST_SYMLINK_TARBALL" "$output"
  else
    cp "$TEST_ARCHIVE" "$output"
  fi
fi
EOF
chmod +x "$MOCK_BIN/curl"

cat > "$MOCK_BIN/wget" <<'EOF'
#!/usr/bin/env bash
set -e
url=""
output=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    -qO)
      shift
      output="$1"
      ;;
    http://*|https://*)
      url="$1"
      ;;
  esac
  shift
done

if [[ "$url" == */SHA256SUMS.txt ]]; then
  if [ "${TEST_FAIL_CHECKSUM_DOWNLOAD:-false}" = true ]; then
    echo "Simulated checksum download failure" >&2
    exit 22
  fi
  if [ "${TEST_INVALID_TARBALL:-false}" = true ]; then
    checksum="$TEST_INVALID_CHECKSUM"
  elif [ "${TEST_MISSING_BINARY:-false}" = true ]; then
    checksum="$TEST_MISSING_BINARY_CHECKSUM"
  elif [ "${TEST_TRAVERSAL_ARCHIVE:-false}" = true ]; then
    checksum="$TEST_TRAVERSAL_CHECKSUM"
  elif [ "${TEST_SYMLINK_ARCHIVE:-false}" = true ]; then
    checksum="$TEST_SYMLINK_CHECKSUM"
  else
    checksum="${TEST_CHECKSUM_OVERRIDE:-$TEST_CHECKSUM}"
  fi
  printf '%s  %s\n' "$checksum" \
    "${TEST_CHECKSUM_FILE_NAME:-$TEST_TARBALL_NAME}" > "$output"
elif [ "${TEST_FAIL_DOWNLOAD:-false}" = true ]; then
  echo "Simulated download failure" >&2
  exit 22
else
  if [ "${TEST_INVALID_TARBALL:-false}" = true ]; then
    cp "$TEST_INVALID_ARCHIVE" "$output"
  elif [ "${TEST_MISSING_BINARY:-false}" = true ]; then
    cp "$TEST_MISSING_BINARY_ARCHIVE" "$output"
  elif [ "${TEST_TRAVERSAL_ARCHIVE:-false}" = true ]; then
    cp "$TEST_TRAVERSAL_TARBALL" "$output"
  elif [ "${TEST_SYMLINK_ARCHIVE:-false}" = true ]; then
    cp "$TEST_SYMLINK_TARBALL" "$output"
  else
    cp "$TEST_ARCHIVE" "$output"
  fi
fi
EOF
chmod +x "$MOCK_BIN/wget"

run_installer() {
  local output_file="$1"
  local system="$2"
  local machine="$3"
  shift 3

  local platform
  local architecture
  case "$system" in
    Darwin) platform="darwin" ;;
    Linux) platform="linux" ;;
    *) echo "Unexpected test platform: $system" >&2; exit 1 ;;
  esac
  case "$machine" in
    x86_64) architecture="x64" ;;
    arm64) architecture="arm64" ;;
    *) architecture="unsupported" ;;
  esac

  env \
    PATH="$MOCK_BIN:/usr/bin:/bin" \
    PREFIX="$TMP_DIR/prefix-$output_file" \
    VERSION="1.2.3" \
    TEST_UNAME_SYSTEM="$system" \
    TEST_UNAME_MACHINE="$machine" \
    TEST_TARBALL_NAME="copilot-$platform-$architecture.tar.gz" \
    TEST_CHECKSUM="$CHECKSUM" \
    TEST_ARCHIVE="$ARCHIVE" \
    TEST_INVALID_CHECKSUM="$INVALID_CHECKSUM" \
    TEST_MISSING_BINARY_CHECKSUM="$MISSING_BINARY_CHECKSUM" \
    TEST_TRAVERSAL_CHECKSUM="$TRAVERSAL_CHECKSUM" \
    TEST_SYMLINK_CHECKSUM="$SYMLINK_CHECKSUM" \
    TEST_INVALID_ARCHIVE="$TMP_DIR/invalid.tar.gz" \
    TEST_MISSING_BINARY_ARCHIVE="$TMP_DIR/copilot-without-binary.tar.gz" \
    TEST_TRAVERSAL_TARBALL="$TMP_DIR/traversal.tar.gz" \
    TEST_SYMLINK_TARBALL="$TMP_DIR/symlink.tar.gz" \
    TEST_TMP_DIRS_FILE="$TMP_DIR/$output_file.tmpdirs" \
    "$@" \
    bash "$ROOT_DIR/install.sh" >"$TMP_DIR/$output_file.log" 2>&1
}

assert_temporary_directory_removed() {
  local name="$1"
  local temporary_directory

  temporary_directory="$(cat "$TMP_DIR/$name.tmpdirs")"
  test -n "$temporary_directory"
  test ! -e "$temporary_directory"
}

assert_install_succeeds() {
  local name="$1"
  local system="$2"
  local machine="$3"
  shift 3

  run_installer "$name" "$system" "$machine" "$@"
  test -x "$TMP_DIR/prefix-$name/bin/copilot"
  test "$("$TMP_DIR/prefix-$name/bin/copilot")" = "Copilot test binary"
  assert_temporary_directory_removed "$name"
}

assert_install_fails() {
  local name="$1"
  local system="$2"
  local machine="$3"
  local expected_error="$4"
  shift 4

  if run_installer "$name" "$system" "$machine" "$@"; then
    echo "Expected $name installation to fail" >&2
    exit 1
  fi
  if ! grep -F "$expected_error" "$TMP_DIR/$name.log" >/dev/null; then
    echo "Expected error '$expected_error' not found in $name log:" >&2
    cat "$TMP_DIR/$name.log" >&2
    exit 1
  fi
  if [ -s "$TMP_DIR/$name.tmpdirs" ]; then
    assert_temporary_directory_removed "$name"
  fi
}

assert_install_succeeds linux-x64 Linux x86_64
assert_install_succeeds linux-arm64 Linux arm64
assert_install_succeeds darwin-x64 Darwin x86_64
assert_install_succeeds darwin-arm64 Darwin arm64
assert_install_fails unsupported-architecture Linux riscv64 "Unsupported architecture"
assert_install_fails checksum-mismatch Linux x86_64 "Checksum validation failed" \
  TEST_CHECKSUM_OVERRIDE=0000000000000000000000000000000000000000000000000000000000000000
assert_install_fails checksum-file-missing Linux x86_64 "No checksum found for" \
  TEST_CHECKSUM_FILE_NAME=unrelated-file.tar.gz
assert_install_fails checksum-download-failure Linux x86_64 "Could not download checksum file" \
  TEST_FAIL_CHECKSUM_DOWNLOAD=true
assert_install_fails download-failure Linux x86_64 "Simulated download failure" \
  TEST_FAIL_DOWNLOAD=true
assert_install_succeeds wget-fallback Linux x86_64 TEST_USE_WGET=true
assert_install_fails malformed-checksum Linux x86_64 "No checksum found for" \
  TEST_CHECKSUM_OVERRIDE=not-a-valid-sha256
assert_install_fails invalid-tarball Linux x86_64 "not a valid tarball" \
  TEST_INVALID_TARBALL=true
assert_install_fails missing-binary Linux x86_64 "does not contain the copilot binary" \
  TEST_MISSING_BINARY=true
assert_install_fails traversal-archive Linux x86_64 "unsafe path" \
  TEST_TRAVERSAL_ARCHIVE=true
assert_install_fails symlink-archive Linux x86_64 "unsupported link" \
  TEST_SYMLINK_ARCHIVE=true
assert_install_fails mkdir-failure Linux x86_64 "Simulated permission failure" \
  TEST_FAIL_MKDIR=true

echo "Install script tests passed"
