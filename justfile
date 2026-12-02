set dotenv-load
set windows-shell := ["powershell.exe", "-NoLogo", "-Command"]

# Cargo `uniffi-bindgen` invocation pinned to the workspace uniffi version.
bindgen := "cargo run --quiet -p uniffi-bindgen --"

# List available recipes.
default:
    @just --list

# Run every Rust test in the workspace.
test:
    cargo test --workspace

# Fast local gate: formatting, clippy, hygiene rules, SwiftLint, shellcheck.
check:
    cargo fmt --all --check
    cargo clippy --workspace --all-targets -- -D warnings
    python3 scripts/check-hygiene.py
    swiftlint lint --strict --quiet
    shellcheck scripts/*.sh .githooks/pre-commit

# Supply chain and secrets: cargo-deny, NuGet audit, gitleaks.
security:
    scripts/check-security.sh

# Rust core coverage gate (default: at least 90% of lines).
coverage min="90":
    scripts/coverage.sh {{min}}

# Install the repository's Git hooks (secrets, hygiene, fmt) for this clone.
install-hooks:
    git config core.hooksPath .githooks

# Generate C# bindings from the host library so the Windows ViewModel tests run off Windows.
[unix]
bindings-csharp:
    cargo build -p app-core --release
    uniffi-bindgen-cs --library target/release/libapp_core.{{ if os() == "macos" { "dylib" } else { "so" } }} --config crates/app-core/uniffi.toml --out-dir generated/windows

# Apple: hosted unit tests on macOS (Debug and Release) and the XCUITest flow on the iOS Simulator.
[macos]
test-apple simulator="iPhone 17 Pro":
    xcodebuild test -project apps/apple/MyApp.xcodeproj -scheme MyApp-macOS -destination 'platform=macOS' -configuration Debug CODE_SIGN_IDENTITY=- -quiet
    xcodebuild test -project apps/apple/MyApp.xcodeproj -scheme MyApp-macOS -destination 'platform=macOS' -configuration Release ENABLE_TESTABILITY=YES CODE_SIGN_IDENTITY=- -quiet
    xcodebuild test -project apps/apple/MyApp.xcodeproj -scheme MyApp-iOS -destination 'platform=iOS Simulator,name={{simulator}}' CODE_SIGN_IDENTITY=- -quiet

# Android: unit tests (debug + release), strict lint and the release build.
[working-directory: 'apps/android']
test-android:
    ./gradlew testDebugUnitTest testReleaseUnitTest lintDebug lintRelease assembleRelease

# Android: Compose UI test on a running emulator or connected device.
[working-directory: 'apps/android']
test-android-ui:
    ./gradlew connectedDebugAndroidTest

# Windows ViewModel tests (any OS; needs generated C# bindings) in Debug and Release.
# Runs inside apps/windows so its global.json (SDK pin + MTP test runner) applies.
[working-directory: 'apps/windows/MyApp.WinUI.Tests']
test-windows:
    dotnet test -c Debug
    dotnet test -c Release

# Build the Rust core for Apple targets, generate Swift bindings and the xcframework.
[macos]
build-apple:
    #!/usr/bin/env bash
    set -euo pipefail
    # Match the app deployment targets so the linker does not warn about newer objects.
    export MACOSX_DEPLOYMENT_TARGET=14.0
    export IPHONEOS_DEPLOYMENT_TARGET=17.0
    # aarch64 targets are the primary slices; the x86_64 ones keep Intel Macs
    # and the Intel iOS Simulator working and are lipo'd into universal libs.
    for target in aarch64-apple-darwin aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-darwin x86_64-apple-ios; do
        cargo build -p app-core --release --target "$target"
    done
    mkdir -p target/universal-macos/release target/universal-ios-sim/release
    lipo -create \
        target/aarch64-apple-darwin/release/libapp_core.a \
        target/x86_64-apple-darwin/release/libapp_core.a \
        -output target/universal-macos/release/libapp_core.a
    lipo -create \
        target/aarch64-apple-ios-sim/release/libapp_core.a \
        target/x86_64-apple-ios/release/libapp_core.a \
        -output target/universal-ios-sim/release/libapp_core.a

    rm -rf generated/apple/bindings generated/apple/headers generated/apple/AppCoreFFI.xcframework
    {{bindgen}} generate \
        --library target/aarch64-apple-darwin/release/libapp_core.dylib \
        --language swift \
        --out-dir generated/apple/bindings

    # Headers-only staging dir: .swift files must not end up inside the xcframework.
    mkdir -p generated/apple/headers
    cp generated/apple/bindings/*.h generated/apple/headers/
    cp generated/apple/bindings/*FFI.modulemap generated/apple/headers/module.modulemap

    xcodebuild -create-xcframework \
        -library target/universal-macos/release/libapp_core.a -headers generated/apple/headers \
        -library target/aarch64-apple-ios/release/libapp_core.a -headers generated/apple/headers \
        -library target/universal-ios-sim/release/libapp_core.a -headers generated/apple/headers \
        -output generated/apple/AppCoreFFI.xcframework

    dest=apps/apple/CorePackage/Sources/AppCore/Generated
    rm -rf "$dest"
    mkdir -p "$dest"
    cp generated/apple/bindings/*.swift "$dest/"

# Generate apps/apple/MyApp.xcodeproj from project.yml.
[macos]
gen-xcode:
    xcodegen generate --spec apps/apple/project.yml --project apps/apple

# Build the Rust core for Android ABIs and generate Kotlin bindings (needs ANDROID_NDK_HOME).
build-android:
    cargo ndk -t arm64-v8a -t x86_64 --platform 26 -o apps/android/app/src/main/jniLibs build -p app-core --release
    {{bindgen}} generate --library apps/android/app/src/main/jniLibs/arm64-v8a/libapp_core.so --language kotlin --no-format --out-dir apps/android/app/src/main/java

# Build the Rust core for Windows x64 and generate C# bindings (needs uniffi-bindgen-cs 0.12.x).
[windows]
build-windows:
    cargo build -p app-core --release --target x86_64-pc-windows-msvc
    Copy-Item -Force target/x86_64-pc-windows-msvc/release/app_core.dll generated/windows/app_core.dll
    uniffi-bindgen-cs --library generated/windows/app_core.dll --config crates/app-core/uniffi.toml --out-dir generated/windows
