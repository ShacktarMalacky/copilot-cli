#!/usr/bin/env bash
set -e

# GitHub Copilot CLI Installation Script
# Usage: curl -fsSL https://gh.io/copilot-install | bash
#    or: wget -qO- https://gh.io/copilot-install | bash
# Use | sudo bash to run as root and install to /usr/local/bin
# Export PREFIX to install to $PREFIX/bin/ directory (default: /usr/local for
# root, $HOME/.local for non-root), e.g., export PREFIX=$HOME/custom to install
# to $HOME/custom/bin

echo "Installing GitHub Copilot CLI..."

# Detect platform
case "$(uname -s || echo "")" in
  Darwin*) PLATFORM="darwin" ;;
  Linux*) PLATFORM="linux" ;;
  *)
    if command -v winget >/dev/null 2>&1; then
      echo "Windows detected. Installing via winget..."
      winget install GitHub.Copilot
      exit $?
    else
      echo "Error: Windows detected but winget not found. Please see https://gh.io/install-copilot-readme" >&2
      exit 1
    fi
    ;;
esac

# Detect architecture
case "$(uname -m)" in
  x86_64|amd64) ARCH="x64" ;;
  aarch64|arm64) ARCH="arm64" ;;
  *) echo "Error: Unsupported architecture $(uname -m)" >&2 ; exit 1 ;;
esac

# Determine download URL based on VERSION
if [ -n "${VERSION:-}" ] && [ "$VERSION" != "latest" ]; then
  # Prefix version with 'v' if not already present
  case "$VERSION" in
    v*) ;;
    *) VERSION="v$VERSION" ;;
  esac
  DOWNLOAD_URL="https://github.com/github/copilot-cli/releases/download/${VERSION}/copilot-${PLATFORM}-${ARCH}.tar.gz"
  CHECKSUMS_URL="https://github.com/github/copilot-cli/releases/download/${VERSION}/SHA256SUMS.txt"
else
  DOWNLOAD_URL="https://github.com/github/copilot-cli/releases/latest/download/copilot-${PLATFORM}-${ARCH}.tar.gz"
  CHECKSUMS_URL="https://github.com/github/copilot-cli/releases/latest/download/SHA256SUMS.txt"
fi
echo "Downloading from: $DOWNLOAD_URL"

# Download and extract with error handling
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT
TMP_TARBALL="$TMP_DIR/copilot-${PLATFORM}-${ARCH}.tar.gz"
download_file() {
  local url="$1"
  local output="$2"
  local downloaded=false

  if command -v curl >/dev/null 2>&1; then
    if curl -fsSL "$url" -o "$output"; then
      downloaded=true
    fi
  fi
  if [ "$downloaded" = false ] && command -v wget >/dev/null 2>&1; then
    if wget -qO "$output" "$url"; then
      downloaded=true
    fi
  fi
  [ "$downloaded" = true ]
}

if ! download_file "$DOWNLOAD_URL" "$TMP_TARBALL"; then
  if command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1; then
    echo "Error: Could not download $DOWNLOAD_URL." >&2
  else
    echo "Error: Neither curl nor wget found. Please install one of them." >&2
  fi
  exit 1
fi

# Download and validate the checksum for the selected archive
TMP_CHECKSUMS="$TMP_DIR/SHA256SUMS.txt"
if ! download_file "$CHECKSUMS_URL" "$TMP_CHECKSUMS"; then
  if command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1; then
    echo "Error: Could not download checksum file." >&2
  else
    echo "Error: Neither curl nor wget found. Please install one of them." >&2
  fi
  exit 1
fi

ARCHIVE_NAME="$(basename "$TMP_TARBALL")"
if ! awk -v archive="$ARCHIVE_NAME" '
  NF >= 2 {
    checksum = $1
    name = $2
    sub(/^\*/, "", name)
    if (length(checksum) == 64 && checksum ~ /^[0-9A-Fa-f]+$/ && name == archive) {
      print checksum "  " archive
      found = 1
      exit
    }
  }
  END { if (!found) exit 1 }
' "$TMP_CHECKSUMS" > "$TMP_DIR/SHA256SUMS.selected"; then
  echo "Error: No checksum found for $ARCHIVE_NAME." >&2
  exit 1
fi

if command -v sha256sum >/dev/null 2>&1; then
  if ! (cd "$TMP_DIR" && sha256sum -c SHA256SUMS.selected >/dev/null 2>&1); then
    echo "Error: Checksum validation failed." >&2
    exit 1
  fi
elif command -v shasum >/dev/null 2>&1; then
  if ! (cd "$TMP_DIR" && shasum -a 256 -c SHA256SUMS.selected >/dev/null 2>&1); then
    echo "Error: Checksum validation failed." >&2
    exit 1
  fi
else
  echo "Error: Neither sha256sum nor shasum found; cannot validate download." >&2
  exit 1
fi
echo "✓ Checksum validated"

# Check that the file is a valid tarball
if ! tar -tzf "$TMP_TARBALL" >/dev/null 2>&1; then
  echo "Error: Downloaded file is not a valid tarball or is corrupted." >&2
  exit 1
fi

# Reject absolute paths and traversal components before extracting
while IFS= read -r archive_entry; do
  case "$archive_entry" in
    /*|../*|*/../*|*/..|*\\*)
      echo "Error: Downloaded archive contains an unsafe path: $archive_entry" >&2
      exit 1
      ;;
  esac
done < <(tar -tzf "$TMP_TARBALL")

while IFS= read -r archive_entry; do
  archive_mode="${archive_entry%% *}"
  case "$archive_mode" in
    l*|h*|s*|p*|b*|c*)
      echo "Error: Downloaded archive contains an unsupported link or special file." >&2
      exit 1
      ;;
  esac
done < <(tar -tvzf "$TMP_TARBALL")

STAGING_DIR="$TMP_DIR/staging"
mkdir -p "$STAGING_DIR"
if ! tar -xzf "$TMP_TARBALL" -C "$STAGING_DIR"; then
  echo "Error: Could not extract the downloaded archive." >&2
  exit 1
fi
if [ ! -f "$STAGING_DIR/copilot" ] || [ -L "$STAGING_DIR/copilot" ]; then
  echo "Error: Downloaded archive does not contain the copilot binary." >&2
  exit 1
fi

# Check if running as root, fallback to non-root
if [ "$(id -u 2>/dev/null || echo 1)" -eq 0 ]; then
  PREFIX="${PREFIX:-/usr/local}"
else
  PREFIX="${PREFIX:-$HOME/.local}"
fi
INSTALL_DIR="$PREFIX/bin"
if ! mkdir -p "$INSTALL_DIR"; then
  echo "Error: Could not create directory $INSTALL_DIR. You may not have write permissions." >&2
  echo "Try running this script with sudo or set PREFIX to a directory you own (e.g., export PREFIX=\$HOME/.local)." >&2
  exit 1
fi

# Install binary
if [ -f "$INSTALL_DIR/copilot" ]; then
  echo "Notice: Replacing copilot binary found at $INSTALL_DIR/copilot."
fi
chmod +x "$STAGING_DIR/copilot"
TEMP_BINARY="$INSTALL_DIR/.copilot.tmp.$$"
if ! cp "$STAGING_DIR/copilot" "$TEMP_BINARY"; then
  echo "Error: Could not stage the copilot binary in $INSTALL_DIR." >&2
  rm -f "$TEMP_BINARY"
  exit 1
fi
chmod +x "$TEMP_BINARY"
if ! mv -f "$TEMP_BINARY" "$INSTALL_DIR/copilot"; then
  echo "Error: Could not install the copilot binary to $INSTALL_DIR/copilot." >&2
  rm -f "$TEMP_BINARY"
  exit 1
fi
echo "✓ GitHub Copilot CLI installed to $INSTALL_DIR/copilot"

# Check if install directory is in PATH
case ":$PATH:" in
  *":$INSTALL_DIR:"*) ;;
  *)
    echo ""
    echo "Warning: $INSTALL_DIR is not in your PATH"
    echo "Add it to your PATH by adding this line to your shell profile:"
    echo "  export PATH=\"\$PATH:$INSTALL_DIR\""
    ;;
esac

echo ""
echo "Installation complete! Run 'copilot help' to get started."
