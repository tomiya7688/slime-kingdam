#!/usr/bin/env bash
set -euo pipefail

GODOT_VERSION="4.8-stable"
GODOT_TEMPLATE_DIR_NAME="4.8.stable"
INSTALL_BIN_DIR="${HOME}/.local/bin"
CONFIG_DIR="${HOME}/.config/godot"
TEMPLATE_BASE_DIR="${HOME}/.local/share/godot/export_templates"
WITH_TEMPLATES=0

for arg in "$@"; do
  case "$arg" in
    --with-export-templates)
      WITH_TEMPLATES=1
      ;;
    *)
      echo "Unknown option: $arg" >&2
      echo "Usage: $0 [--with-export-templates]" >&2
      exit 1
      ;;
  esac
done

mkdir -p "$INSTALL_BIN_DIR" "$CONFIG_DIR"

if [[ ! -x "${INSTALL_BIN_DIR}/godot" ]]; then
  TMP_DIR="$(mktemp -d)"
  trap 'rm -rf "$TMP_DIR"' EXIT
  ZIP_URL="https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}/Godot_v${GODOT_VERSION}_linux.x86_64.zip"
  echo "Downloading Godot ${GODOT_VERSION}..."
  curl -fSL "$ZIP_URL" -o "${TMP_DIR}/godot.zip"
  unzip -q "${TMP_DIR}/godot.zip" -d "${TMP_DIR}/out"
  BIN_FILE="$(find "${TMP_DIR}/out" -maxdepth 2 -type f -name 'Godot_*linux.x86_64' | head -n 1)"
  if [[ -z "$BIN_FILE" ]]; then
    echo "Failed to locate extracted Godot binary." >&2
    exit 1
  fi
  mv "$BIN_FILE" "${INSTALL_BIN_DIR}/godot"
  chmod +x "${INSTALL_BIN_DIR}/godot"
  ln -sf "${INSTALL_BIN_DIR}/godot" "${INSTALL_BIN_DIR}/godot4"
  echo "Installed Godot binary to ${INSTALL_BIN_DIR}/godot"
else
  echo "Godot already installed at ${INSTALL_BIN_DIR}/godot"
fi

# Ensure ~/.local/bin is in PATH for future shells
for rc in "${HOME}/.bashrc" "${HOME}/.profile"; do
  if [[ -f "$rc" ]] && ! grep -q '\.local/bin' "$rc"; then
    printf '\nexport PATH="$HOME/.local/bin:$PATH"\n' >> "$rc"
  fi
done

# Configure Android SDK / JDK paths for Godot exports when present
EDITOR_SETTINGS="${CONFIG_DIR}/editor_settings-4.8.tres"
if [[ ! -f "$EDITOR_SETTINGS" ]]; then
  cat > "$EDITOR_SETTINGS" <<EOF
[gd_resource type="EditorSettings" format=3]

[resource]
export/android/java_sdk_path = "${JAVA_HOME:-/usr/lib/jvm/java-21-openjdk-amd64}"
export/android/android_sdk_path = "${ANDROID_HOME:-/opt/android-sdk}"
EOF
  echo "Created Godot editor settings at ${EDITOR_SETTINGS}"
fi

if [[ "$WITH_TEMPLATES" -eq 1 ]]; then
  DEST_TEMPLATE_DIR="${TEMPLATE_BASE_DIR}/${GODOT_TEMPLATE_DIR_NAME}"
  if [[ ! -d "$DEST_TEMPLATE_DIR" ]]; then
    TMP_TPL="$(mktemp -d)"
    trap 'rm -rf "$TMP_TPL"' EXIT
    TPL_URL="https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}/Godot_v${GODOT_VERSION}_export_templates.tpz"
    echo "Downloading export templates ${GODOT_VERSION}..."
    curl -fSL "$TPL_URL" -o "${TMP_TPL}/templates.tpz"
    mkdir -p "$DEST_TEMPLATE_DIR"
    unzip -q "${TMP_TPL}/templates.tpz" -d "${TMP_TPL}/extracted"
    mv "${TMP_TPL}/extracted/templates/"* "$DEST_TEMPLATE_DIR/"
    echo "Installed export templates to ${DEST_TEMPLATE_DIR}"
  else
    echo "Export templates already installed at ${DEST_TEMPLATE_DIR}"
  fi
fi

"${INSTALL_BIN_DIR}/godot" --version

if [[ ! -x "${INSTALL_BIN_DIR}/pixel-cli" ]]; then
  if command -v cargo >/dev/null 2>&1; then
    TMP_DOT="$(mktemp -d)"
    trap 'rm -rf "$TMP_DOT"' EXIT
    echo "Cloning dot_editor and building hyper-dot-cli..."
    git clone --depth=1 https://github.com/tomiya7688/dot_editor.git "${TMP_DOT}/dot_editor"
    cargo build --release --manifest-path "${TMP_DOT}/dot_editor/rust/Cargo.toml" -p hyper-dot-cli
    cp "${TMP_DOT}/dot_editor/rust/target/release/pixel-cli" "${INSTALL_BIN_DIR}/pixel-cli"
    cp "${TMP_DOT}/dot_editor/rust/target/release/cli-anything-dot-editor" "${INSTALL_BIN_DIR}/cli-anything-dot-editor"
    chmod +x "${INSTALL_BIN_DIR}/pixel-cli" "${INSTALL_BIN_DIR}/cli-anything-dot-editor"
    echo "Installed pixel-cli to ${INSTALL_BIN_DIR}/pixel-cli"
  else
    echo "Warning: cargo not found; skipping pixel-cli build" >&2
  fi
fi
if [[ -x "${INSTALL_BIN_DIR}/pixel-cli" ]]; then
  "${INSTALL_BIN_DIR}/pixel-cli" --version
fi
