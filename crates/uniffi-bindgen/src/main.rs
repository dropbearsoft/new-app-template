//! Local `uniffi-bindgen` CLI.
//!
//! Building it from the workspace guarantees the generator matches the exact
//! `uniffi` version compiled into `app-core`, so Swift/Kotlin bindings never
//! drift from the scaffolding (`cargo run -p uniffi-bindgen -- generate ...`).

#![forbid(unsafe_code)]

/// Entry point: forwards CLI arguments to UniFFI's bindgen driver.
fn main() {
    uniffi::uniffi_bindgen_main();
}
