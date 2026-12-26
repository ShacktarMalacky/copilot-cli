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
  echo "Linux"
elif [ "${1:-}" = "-m" ]; then
  echo "${TEST_UNAME_MACHINE:-x86_64}"
fi
EOF
chmod +x "$MOCK_BIN/uname"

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
  printf '%s  copilot-linux-x64.tar.gz\n' "$TEST_CHECKSUM" > "$output"
else
  cp "$TEST_ARCHIVE" "$output"
fi
EOF
chmod +x "$MOCK_BIN/curl"

PREFIX="$TMP_DIR/prefix"
TEST_UNAME_MACHINE=x86_64 \
TEST_CHECKSUM="$CHECKSUM" \
TEST_ARCHIVE="$ARCHIVE" \
PATH="$MOCK_BIN:/usr/bin:/bin" \
PREFIX="$PREFIX" \
VERSION="1.2.3" \
bash "$ROOT_DIR/install.sh" >/dev/null

test -x "$PREFIX/bin/copilot"
test "$("$PREFIX/bin/copilot")" = "Copilot test binary"

if TEST_UNAME_MACHINE=riscv64 PATH="$MOCK_BIN:/usr/bin:/bin" bash "$ROOT_DIR/install.sh" >/dev/null 2>&1; then
  echo "Expected unsupported architecture to fail" >&2
  exit 1
fi

echo "Install script tests passed"
