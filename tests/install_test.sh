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

cat > "$MOCK_BIN/curl" <<'EOF'
#!/usr/bin/env bash
set -e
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
  printf '%s  %s\n' "${TEST_CHECKSUM_OVERRIDE:-$TEST_CHECKSUM}" \
    "${TEST_CHECKSUM_FILE_NAME:-$TEST_TARBALL_NAME}" > "$output"
elif [ "${TEST_FAIL_DOWNLOAD:-false}" = true ]; then
  echo "Simulated download failure" >&2
  exit 22
else
  cp "$TEST_ARCHIVE" "$output"
fi
EOF
chmod +x "$MOCK_BIN/curl"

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

  run_installer "$name" "$system" "$machine"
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
  grep -F "$expected_error" "$TMP_DIR/$name.log" >/dev/null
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

echo "Install script tests passed"
