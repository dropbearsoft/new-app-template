#!/usr/bin/env python3
"""Repository hygiene gate (zero dependencies, Python 3.9+).

Enforces the AGENTS.md rules that compilers and linters do not:
file-size ceilings, banned production patterns per language, justified
escape hatches, and test integrity (no skipped or assertion-free tests).

Usage: python3 scripts/check-hygiene.py   (exit 1 on any violation)
"""

from __future__ import annotations

import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MAX_LINES = 500
SOURCE_EXTS = {".rs", ".swift", ".kt", ".kts", ".cs", ".py", ".sh", ".ps1", ".xaml"}

# Generated or vendored code is never checked (and never hand-edited).
GENERATED_PREFIXES = (
    "generated/",
    "apps/apple/CorePackage/Sources/AppCore/Generated/",
    "apps/android/app/src/main/java/uniffi/",
    "apps/android/gradlew",
)

# (pattern, message) pairs that are banned outright in production code.
BANNED = {
    ".rs": [
        (r"\.unwrap\(\)", "`.unwrap()` in production Rust"),
        (r"\.expect\(", "`.expect()` in production Rust"),
        (r"\b(panic|todo|unimplemented|dbg)!\(", "panicking/debug macro in production Rust"),
        (r"\b(RefCell|UnsafeCell|ManuallyDrop)\b|\bCell<|\bRc(<|::)|\btransmute\b",
         "borrow-checker workaround type in production Rust"),
    ],
    ".swift": [
        (r"(?<![\w.])(print|debugPrint)\(", "`print`/`debugPrint` in production Swift"),
        (r"\btry!", "`try!` in production Swift"),
    ],
    ".kt": [
        (r"!!", "`!!` force-unwrap in production Kotlin"),
        (r"\bGlobalScope\b", "`GlobalScope` in production Kotlin"),
        (r"(?<![\w.])println\(", "`println` in production Kotlin"),
    ],
    ".cs": [
        (r"\bConsole\.Write", "`Console.Write*` in production C#"),
        (r"\bDateTime(Offset)?\.(Utc)?Now\b", "direct clock access in C# (inject TimeProvider)"),
    ],
}

# Escape hatches that are allowed only with a comment on the same or previous line.
NEEDS_JUSTIFICATION = {
    ".rs": (r"#\[allow\(", r"//\s*allow:"),
    ".swift": (r"\bas!|\bfatalError\(|\bunsafeBitCast\(", r"//"),
    ".cs": (r"#pragma warning disable", r"//\s*allow:"),
}

SKIP_MARKERS = re.compile(
    r"#\[ignore\]|\.disabled\(|XCTSkip|\bSkip\s*=|@Ignore\b|\btest\.skip\(|\.skip\(\s*\)"
)
TEST_MARKERS = re.compile(
    r"#\[(tokio::)?test(\(.*\))?\]|@Test\b|\[(Fact|Theory)\]|^\s*func test\w*\(", re.M
)
ASSERTION = re.compile(
    r"\bassert|#expect|#require|XCTAssert|XCTWaiter|\bAssert\.|waitUntil|\bcheck\("
)


def tracked_files() -> list[str]:
    """Return tracked plus untracked-but-not-ignored paths, relative to ROOT."""
    out = subprocess.run(
        ["git", "ls-files", "--cached", "--others", "--exclude-standard"],
        cwd=ROOT, capture_output=True, text=True, check=True,
    ).stdout
    return sorted({p for p in out.splitlines() if (ROOT / p).is_file()})


def is_generated(path: str) -> bool:
    """True for generated/vendored files that must not be linted."""
    return path.startswith(GENERATED_PREFIXES)


def is_test(path: str) -> bool:
    """True for test sources, which may use unwrap/expect/etc. freely."""
    name = Path(path).name
    return (
        name == "tests.rs"
        or "/tests/" in f"/{path}"
        or "/Tests/" in path
        or "/src/test/" in path
        or "/src/androidTest/" in path
        or ".Tests/" in path
    )


def strip_comment(line: str) -> str:
    """Drop a trailing `//` comment and string literals (good-enough heuristic)."""
    line = re.sub(r'"(\\.|[^"\\])*"', '""', line)
    return line.split("//", 1)[0]


def check_size(path: str, lines: list[str], errors: list[str]) -> None:
    """Enforce the line ceiling for non-test sources and forbid empty sources."""
    if not any(l.strip() for l in lines):
        errors.append(f"{path}: empty source file")
    elif not is_test(path) and len(lines) > MAX_LINES:
        errors.append(f"{path}: {len(lines)} lines (max {MAX_LINES})")


def check_banned(path: str, ext: str, lines: list[str], errors: list[str]) -> None:
    """Report banned patterns and unjustified escape hatches in production code."""
    if is_test(path):
        return
    for i, raw in enumerate(lines, 1):
        code = strip_comment(raw)
        for pattern, message in BANNED.get(ext, []):
            if re.search(pattern, code):
                errors.append(f"{path}:{i}: {message}")
        if ext in NEEDS_JUSTIFICATION:
            hatch, comment = NEEDS_JUSTIFICATION[ext]
            previous = lines[i - 2] if i > 1 else ""
            if re.search(hatch, code) and not (re.search(comment, raw) or re.search(comment, previous)):
                errors.append(f"{path}:{i}: escape hatch needs a justifying comment")


def check_crate_root(path: str, text: str, errors: list[str]) -> None:
    """Production Rust crate roots must forbid unsafe code."""
    if re.fullmatch(r"crates/[^/]+/src/(lib|main)\.rs", path) and "#![forbid(unsafe_code)]" not in text:
        errors.append(f"{path}: missing #![forbid(unsafe_code)]")


def function_body(text: str, start: int) -> str:
    """Return the brace-balanced body of the first `{...}` block after `start`."""
    open_at = text.find("{", start)
    if open_at < 0:
        return ""
    depth = 0
    for j in range(open_at, len(text)):
        depth += {"{": 1, "}": -1}.get(text[j], 0)
        if depth == 0:
            return text[open_at:j + 1]
    return text[open_at:]


def check_tests(path: str, text: str, errors: list[str]) -> None:
    """Forbid skipped tests and tests whose body contains no assertion."""
    if not is_test(path):
        return
    for i, line in enumerate(text.splitlines(), 1):
        if SKIP_MARKERS.search(line):
            errors.append(f"{path}:{i}: skipped/disabled test (fix the code instead)")
    for match in TEST_MARKERS.finditer(text):
        body = function_body(text, match.end())
        if body and not ASSERTION.search(body):
            line = text.count("\n", 0, match.start()) + 1
            errors.append(f"{path}:{line}: test without any assertion")


def main() -> int:
    """Run every check over the repository; print violations and return 1 if any."""
    errors: list[str] = []
    for path in tracked_files():
        ext = Path(path).suffix
        if ext not in SOURCE_EXTS or is_generated(path):
            continue
        text = (ROOT / path).read_text(encoding="utf-8")
        lines = text.splitlines()
        check_size(path, lines, errors)
        check_banned(path, ext, lines, errors)
        if ext == ".rs":
            check_crate_root(path, text, errors)
        check_tests(path, text, errors)
    for error in errors:
        print(error, file=sys.stderr)
    print(f"hygiene: {'FAILED' if errors else 'ok'} ({len(errors)} issue(s))")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
