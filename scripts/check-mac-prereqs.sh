#!/usr/bin/env bash
set -euo pipefail

# Read-only prerequisite checker for macOS (Apple Silicon & Intel).
# Exits 0 if all required tools are present, 1 if anything is missing.
#
# Usage:
#   scripts/check-mac-prereqs.sh                 # Check everything (Apple + Android)
#   scripts/check-mac-prereqs.sh --skip-android  # Check Rust + Apple tools only

SKIP_ANDROID=0

for arg in "$@"; do
  case "$arg" in
    --skip-android) SKIP_ANDROID=1 ;;
    -h|--help)
      echo "Usage: $0 [--skip-android]"
      exit 0
      ;;
    *)
      echo "Unknown option: $arg" >&2
      exit 1
      ;;
  esac
done

# Include common tool paths for detection without modifying the user's shell config
export PATH="$HOME/.cargo/bin:$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/opt/local/bin:/opt/local/sbin:$PATH"

ARCH="$(uname -m)"
MACOS_VER="$(sw_vers -productVersion 2>/dev/null || echo 'unknown')"
MISSING_COUNT=0
WARN_COUNT=0
HINTS=()

HAS_BREW=0
HAS_PORT=0
command -v brew >/dev/null 2>&1 && HAS_BREW=1
command -v port >/dev/null 2>&1 && HAS_PORT=1

ok()      { printf "  [OK]      %s\n" "$1"; }
warn()    { printf "  [WARN]    %s\n" "$1"; WARN_COUNT=$((WARN_COUNT + 1)); }
missing() {
  printf "  [MISSING] %s\n" "$1"
  MISSING_COUNT=$((MISSING_COUNT + 1))
  if [[ -n "${2:-}" ]]; then
    HINTS+=("$1 -> $2")
  fi
}

echo "=== macOS Prerequisite Audit (macOS $MACOS_VER / $ARCH) ==="
if [[ "$HAS_BREW" -eq 1 && "$HAS_PORT" -eq 1 ]]; then
  ok "Package managers: Homebrew + MacPorts"
elif [[ "$HAS_BREW" -eq 1 ]]; then
  ok "Package manager: Homebrew ($(brew --version | head -n 1))"
elif [[ "$HAS_PORT" -eq 1 ]]; then
  ok "Package manager: MacPorts ($(port version))"
else
  warn "Neither Homebrew nor MacPorts detected on PATH"
fi

# ---------------------------------------------------------------------------
# 1. Xcode & Command Line Tools
# ---------------------------------------------------------------------------
echo ""
echo "--- 1. Xcode & Command Line Tools ---"
if xcode-select -p >/dev/null 2>&1; then
  ok "Xcode CLI Tools: $(xcode-select -p)"
else
  missing "Xcode Command Line Tools" "xcode-select --install"
fi

if xcodebuild -version >/dev/null 2>&1; then
  ok "Full Xcode: $(xcodebuild -version | tr '\n' ' ' | sed 's/ $//')"
else
  missing "Full Xcode (required for XCFrameworks & iOS Simulator)" \
    "Install Xcode, then run: sudo xcode-select -s /Applications/Xcode.app/Contents/Developer"
fi

# ---------------------------------------------------------------------------
# 2. Rust Toolchain (rustup + targets)
# ---------------------------------------------------------------------------
echo ""
echo "--- 2. Rust (rustup) & Cross-Compilation Targets ---"
if command -v rustup >/dev/null 2>&1; then
  ok "rustup: $(rustup --version 2>/dev/null | head -n 1)"
else
  missing "rustup" "curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh"
fi

if command -v rustc >/dev/null 2>&1; then
  RUSTC_PATH="$(command -v rustc)"
  ok "rustc: $(rustc --version) ($RUSTC_PATH)"
  if [[ "$RUSTC_PATH" == /opt/local/* || "$RUSTC_PATH" == /opt/homebrew/* ]]; then
    warn "rustc is coming from $RUSTC_PATH instead of rustup (~/.cargo/bin). Put \$HOME/.cargo/bin earlier in PATH."
  fi
else
  missing "rustc" "Install via rustup"
fi

RUST_TARGETS=(
  aarch64-apple-darwin
  x86_64-apple-darwin
  aarch64-apple-ios
  aarch64-apple-ios-sim
  x86_64-apple-ios
)
if [[ "$SKIP_ANDROID" -eq 0 ]]; then
  RUST_TARGETS+=(
    aarch64-linux-android
    x86_64-linux-android
  )
fi

if command -v rustup >/dev/null 2>&1; then
  INSTALLED_TARGETS="$(rustup target list --installed)"
  MISSING_TARGETS=()
  for target in "${RUST_TARGETS[@]}"; do
    if printf '%s\n' "$INSTALLED_TARGETS" | grep -qx "$target"; then
      ok "Rust target: $target"
    else
      printf "  [MISSING] Rust target: %s\n" "$target"
      MISSING_COUNT=$((MISSING_COUNT + 1))
      MISSING_TARGETS+=("$target")
    fi
  done
  if [[ "${#MISSING_TARGETS[@]}" -gt 0 ]]; then
    HINTS+=("Rust targets -> rustup target add ${MISSING_TARGETS[*]}")
  fi
fi

# ---------------------------------------------------------------------------
# 3. Build & Apple Project Tools
# ---------------------------------------------------------------------------
echo ""
echo "--- 3. Build & Apple Project Tools ---"
if command -v just >/dev/null 2>&1; then
  ok "just: $(just --version)"
else
  if [[ "$HAS_BREW" -eq 1 ]]; then
    missing "just" "brew install just  (or direct: curl --proto '=https' --tlsv1.2 -sSf https://just.systems/install.sh | bash -s -- --to ~/.local/bin)"
  else
    missing "just" "curl --proto '=https' --tlsv1.2 -sSf https://just.systems/install.sh | bash -s -- --to ~/.local/bin"
  fi
fi

if command -v xcodegen >/dev/null 2>&1; then
  ok "xcodegen: $(xcodegen --version)"
else
  if [[ "$HAS_BREW" -eq 1 ]]; then
    missing "xcodegen" "brew install xcodegen"
  elif [[ "$HAS_PORT" -eq 1 ]]; then
    missing "xcodegen" "sudo port install xcodegen"
  else
    missing "xcodegen" "Download artifact bundle from https://github.com/yonaskolb/XcodeGen/releases/latest"
  fi
fi

# ---------------------------------------------------------------------------
# 4. Android Toolchain (Optional)
# ---------------------------------------------------------------------------
if [[ "$SKIP_ANDROID" -eq 0 ]]; then
  echo ""
  echo "--- 4. Android Toolchain ---"

  # The Gradle wrapper (9.9.x) runs on this JDK and app/build.gradle.kts pins
  # `jvmToolchain(25)`, so exactly a JDK 25 must be discoverable.
  JAVA_25="$(/usr/libexec/java_home -v 25 2>/dev/null || true)"
  if [[ -n "$JAVA_25" ]]; then
    ok "JDK 25: $JAVA_25"
  else
    if [[ "$HAS_BREW" -eq 1 ]]; then
      missing "JDK 25" "brew install --cask temurin@25"
    elif [[ "$HAS_PORT" -eq 1 ]]; then
      missing "JDK 25" "sudo port install openjdk25-temurin"
    else
      missing "JDK 25" "Download Temurin 25 from https://adoptium.net/"
    fi
  fi

  if command -v cargo-ndk >/dev/null 2>&1; then
    ok "cargo-ndk: $(cargo ndk --version)"
  else
    missing "cargo-ndk" "cargo install cargo-ndk --locked"
  fi

  SDK_DIR="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}"
  if [[ -d "$SDK_DIR" ]]; then
    ok "Android SDK dir: $SDK_DIR"
  else
    missing "Android SDK ($SDK_DIR)" "Install via Android Studio or Command Line Tools: https://developer.android.com/studio"
  fi

  SDKMANAGER="$SDK_DIR/cmdline-tools/latest/bin/sdkmanager"
  if [[ -x "$SDKMANAGER" ]]; then
    ok "sdkmanager: $SDKMANAGER"
  else
    warn "sdkmanager not found at $SDKMANAGER (optional if managing SDK/NDK via Android Studio)"
  fi

  # compileSdk is the Android 17 minor release 37.1 (AGP 9.5 supports up to API 37).
  if [[ -d "$SDK_DIR/platforms/android-37.1" ]]; then
    ok "Android Platform: android-37.1"
  else
    missing "Android Platform API 37.1" "sdkmanager \"platforms;android-37.1\""
  fi

  # AGP 9.5 uses SDK Build Tools 36.0.0 by default.
  if [[ -d "$SDK_DIR/build-tools/36.0.0" ]]; then
    ok "Android Build Tools: 36.0.0"
  else
    missing "Android Build Tools 36.0.0" "sdkmanager \"build-tools;36.0.0\""
  fi

  NDK_LATEST=""
  if [[ -d "$SDK_DIR/ndk" ]]; then
    # Version-sorted so e.g. 30.x wins over 28.x; empty when no NDK is installed.
    NDK_LATEST="$(find "$SDK_DIR/ndk" -mindepth 1 -maxdepth 1 -type d -exec basename {} \; | sort -V | tail -n 1)"
  fi
  if [[ -n "$NDK_LATEST" ]]; then
    ok "Android NDK: $NDK_LATEST ($SDK_DIR/ndk/$NDK_LATEST)"
  else
    missing "Android NDK" "sdkmanager --list | grep 'ndk;'  then  sdkmanager \"ndk;<version>\""
  fi

  # `just build-android` reads ANDROID_NDK_HOME from the environment or the
  # git-ignored repo-root .env (loaded by `set dotenv-load` in the justfile).
  REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  ENV_NDK=""
  if [[ -f "$REPO_ROOT/.env" ]]; then
    ENV_NDK="$(sed -n 's/^ANDROID_NDK_HOME=//p' "$REPO_ROOT/.env" | tail -n 1)"
  fi
  NDK_HOME="${ANDROID_NDK_HOME:-$ENV_NDK}"
  if [[ -n "$NDK_HOME" && -d "$NDK_HOME" ]]; then
    ok "ANDROID_NDK_HOME: $NDK_HOME"
  elif [[ -n "$NDK_HOME" ]]; then
    missing "ANDROID_NDK_HOME points to a missing directory ($NDK_HOME)" "Fix ANDROID_NDK_HOME in $REPO_ROOT/.env"
  elif [[ -n "$NDK_LATEST" ]]; then
    missing "ANDROID_NDK_HOME (needed by just build-android)" \
      "printf 'ANDROID_HOME=%s\\nANDROID_NDK_HOME=%s\\n' '$SDK_DIR' '$SDK_DIR/ndk/$NDK_LATEST' > '$REPO_ROOT/.env'"
  else
    missing "ANDROID_NDK_HOME (needed by just build-android)" "Install an NDK first, then set it in $REPO_ROOT/.env"
  fi

  # Gradle finds the SDK via ANDROID_HOME or apps/android/local.properties.
  if [[ -n "${ANDROID_HOME:-}" || -f "$REPO_ROOT/apps/android/local.properties" ]]; then
    ok "Gradle can locate the SDK (ANDROID_HOME or apps/android/local.properties)"
  else
    warn "Neither ANDROID_HOME nor apps/android/local.properties is set; Gradle builds outside Android Studio will fail. Fix: echo \"sdk.dir=$SDK_DIR\" > $REPO_ROOT/apps/android/local.properties"
  fi
fi

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
echo ""
echo "=== Summary: $MISSING_COUNT missing, $WARN_COUNT warning(s) ==="
if [[ "${#HINTS[@]}" -gt 0 ]]; then
  echo ""
  echo "Suggested fixes:"
  for hint in "${HINTS[@]}"; do
    printf "  - %s\n" "$hint"
  done
fi

if [[ "$MISSING_COUNT" -gt 0 ]]; then
  exit 1
fi
exit 0
