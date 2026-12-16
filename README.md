# MyApp — Rust core + native UIs

One Rust business-logic crate (`crates/app-core`) exported with
[UniFFI 0.32](https://mozilla.github.io/uniffi-rs/) proc-macros to:

| Platform | UI | Bindings |
| --- | --- | --- |
| iOS 17+ / macOS 14+ | SwiftUI (`apps/apple`) | Swift via local `uniffi-bindgen` → `AppCoreFFI.xcframework` |
| Android 8.0+ (API 26) | Jetpack Compose + Material 3 Adaptive + Navigation 3 (list-detail), Koin DI (`apps/android`) | Kotlin via local `uniffi-bindgen` + JNA |
| Windows 10 1809+ | WinUI 3 on .NET 11 (`apps/windows`) | C# via `uniffi-bindgen-cs` 0.12 |

`AppEngine.connect()` starts a background Tokio task that pushes a
`SessionSnapshot` every 2 s through the synchronous `StateObserver` callback
interface; each UI marshals it onto its main thread.

## Prerequisites (all platforms)

- Rust via `rustup` (`rust-toolchain.toml` pins stable and installs targets)
- [`just`](https://github.com/casey/just)

On macOS, audit everything (read-only) with:

```bash
scripts/check-mac-prereqs.sh
```

On Windows, run the equivalent from PowerShell (add `-SkipAndroid` to check
only the Rust + WinUI toolchain):

```powershell
powershell -ExecutionPolicy Bypass -File scripts\check-windows-prereqs.ps1
```

```bash
just test
```

## macOS / iOS (SweetPad + XcodeGen)

Needs Xcode 16+, [XcodeGen](https://github.com/yonaskolb/XcodeGen) 2.44+ and,
for VS Code, the SweetPad extension.

```bash
just build-apple
```

```bash
just gen-xcode
```

Then open `apps/apple/MyApp.xcodeproj` in Xcode, or in VS Code run
**SweetPad: Build & Run** and pick `MyApp-iOS` or `MyApp-macOS`. Source folders
are XcodeGen *synced folders*, so adding/removing Swift files needs no
regeneration; rerun `just gen-xcode` only after editing `project.yml`.

## Android (`cargo-ndk`)

Needs JDK 25 (e.g. Temurin), the Android SDK with `platforms;android-37.1` and
`build-tools;36.0.0`, an NDK, and `cargo install cargo-ndk`. Point the build at
the NDK in the git-ignored repo-root `.env` (loaded by `just`):

```bash
printf 'ANDROID_HOME=%s\nANDROID_NDK_HOME=%s\n' "$HOME/Library/Android/sdk" "$(ls -d $HOME/Library/Android/sdk/ndk/* | tail -1)" > .env
```

```bash
just build-android
```

```bash
cd apps/android && ./gradlew assembleDebug
```

The project uses AGP 9.5 (built-in Kotlin, so no `kotlin-android` plugin) on
the checked-in Gradle 9.9 wrapper. Outside Android Studio, Gradle needs
`ANDROID_HOME` or `apps/android/local.properties` (`sdk.dir=...`).

## Windows (`uniffi-bindgen-cs`)

Needs the .NET 11 SDK and Visual Studio with the WinUI application workload, the
`x86_64-pc-windows-msvc` Rust target and the C# generator matching UniFFI 0.32:

```bash
cargo install uniffi-bindgen-cs --git https://github.com/NordSecurity/uniffi-bindgen-cs --tag v0.12.1+v0.32.2
```

```bash
just build-windows
```

```bash
dotnet build apps/windows/MyApp.WinUI -p:Platform=x64
```

## Tests and quality gates

Run `just install-hooks` once per clone: the pre-commit hook blocks staged
secrets, hygiene violations and unformatted Rust.

```bash
just check
```

```bash
just security
```

```bash
just coverage
```

```bash
just test-apple
```

```bash
just test-android
```

```bash
just test-windows
```

`just test-windows` runs anywhere once C# bindings exist (`just build-windows`
on Windows, `just bindings-csharp` on macOS/Linux). The Android Compose UI
test needs a running emulator: `just test-android-ui`. CI
(`.github/workflows/ci.yml`) runs every gate on all three platforms, including
the full WinUI build on `windows-latest`.

**Release builds have no identity.** The `demo-user` placeholder exists only
in Debug builds; in Release the user id is empty and `connect` fails with
`InvalidInput` until you wire real authentication into each composition root.

## Dependency pins

`uniffi` stays on 0.32.x until `uniffi-bindgen-cs` ships a release for a newer
UniFFI (its tag names the supported version, e.g. `v0.12.1+v0.32.2`); bumping
the core alone breaks the Windows bindings.

## After changing the Rust API

Any change to an `#[uniffi::export]` item requires rerunning the matching
`just build-*` recipe(s) and updating the Swift, Kotlin and C# call sites.
See `AGENTS.md` for the full guardrails.

## License

[MIT No Attribution](LICENSE) (MIT-0): use, change and ship apps built from
this template without keeping a copyright notice. Third-party dependencies
keep their own licences.
