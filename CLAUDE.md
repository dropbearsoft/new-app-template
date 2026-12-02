# AI Coding Guardrails

This repository shares one Rust core (`crates/app-core`, UniFFI 0.32 proc-macros)
across native UIs: SwiftUI (iOS + macOS), Jetpack Compose (Android) and WinUI 3
(Windows). These rules are mandatory for humans and AI agents alike.

## Hard rules

1. **Keep `crates/app-core` 100% platform-agnostic.** No OS/platform crates
   (`objc2`, `windows`, `jni`, `core-foundation`, ...). Abstract OS hooks behind
   `#[uniffi::export(callback_interface)]` traits implemented natively.
2. **Never hold a `std::sync::Mutex` / `std::sync::RwLock` guard across an
   `.await` point** or while calling foreign code. Clone the `Arc` observer
   handle out of the lock first, release the lock, then invoke the callback.
3. **Keep every `#[uniffi::export(callback_interface)]` method strictly
   synchronous** (returning `()`); never export async callback methods.
4. **Always annotate exported async `impl` blocks / functions with
   `#[uniffi::export(async_runtime = "tokio")]`.**
5. **Always call `clear_observer()` on ViewModel / Window teardown** to break
   the cross-FFI reference cycle (Rust holds a strong ref to the native observer).
6. **Never put `.xcconfig`, `.storekit` or `.env` files inside XcodeGen
   synchronized source folders** (`apps/apple/Shared`, `apps/apple/iOS`,
   `apps/apple/macOS`). Use `apps/apple/Config/`.
7. **Run the relevant `just build-*` recipe immediately after changing any
   `#[uniffi::export]` signature**, then update all three native call sites.

## Conventions

- Never name the Rust crate `core` (it shadows `::core`).
- Snapshots, not shared pointers: return `uniffi::Record` / `uniffi::Enum`
  values across the boundary.
- Never hand-edit generated files: `generated/`, `apps/apple/*.xcodeproj`,
  `apps/apple/CorePackage/Sources/AppCore/Generated/`,
  `apps/android/app/src/main/java/uniffi/`.
- Business rules and validation live in Rust (`state.rs`) with typed errors
  (`CoreError`) and typed codes (`SessionStatus`); user-facing copy lives in
  the native UI layer (String Catalog literals, `strings.xml`, `Resources.resw`).
- Demo/debug helpers exist only in Debug builds (`AppConfiguration`,
  `BuildConfig.DEMO_USER_ID`, `AppConfig`), each with a test that runs in
  both Debug and Release.
- No `.unwrap()` / `.expect()` / `panic!` in non-test Rust code; tests live in
  `src/tests.rs`, separate from production code.

## Commands

| Task | Command |
| --- | --- |
| Rust tests | `just test` |
| Apple core + Swift bindings | `just build-apple` |
| Regenerate Xcode project | `just gen-xcode` |
| Android core + Kotlin bindings | `just build-android` |
| Windows core + C# bindings | `just build-windows` |
| C# bindings on macOS/Linux (for ViewModel tests) | `just bindings-csharp` |
| Lint gate: fmt, clippy, hygiene, SwiftLint, shellcheck | `just check` |
| Supply chain + secrets: cargo-deny, NuGet audit, gitleaks | `just security` |
| Rust coverage gate (>= 90% lines) | `just coverage` |
| Apple unit tests (Debug + Release) + XCUITest | `just test-apple` |
| Android unit tests, strict lint, release build | `just test-android` |
| Android Compose UI test (emulator running) | `just test-android-ui` |
| Windows ViewModel tests (any OS) | `just test-windows` |
| Install pre-commit hook | `just install-hooks` |

## Quality limits and test integrity

- Non-test source files <= 500 lines, functions <= 80 lines, complexity <= 20
  (`scripts/check-hygiene.py`, `clippy.toml`, `.swiftlint.yml`).
- Never weaken a test to make it pass: no skipped/disabled tests, no
  assertion-free tests, no loosened expectations (enforced by the hygiene
  script). A failing test means production code is wrong until proven otherwise.
- Every escape hatch needs a justifying comment: Rust `#[allow]` and C#
  `#pragma warning disable` take `// allow: ...`; Swift `as!`/`fatalError`
  take a comment on the same or previous line.
- CI (`.github/workflows/ci.yml`) runs all of the above on every push and PR.
