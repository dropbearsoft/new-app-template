#!/usr/bin/env bash
# Coverage report and gate for the shared Rust core (the business logic).
# Native ViewModel coverage is collected by each platform's test run:
#   Apple:   xcodebuild test ... -enableCodeCoverage YES  (scheme gathers it)
#   Android: ./gradlew createDebugUnitTestCoverageReport
#   Windows: dotnet test -- --coverage --coverage-output-format cobertura
# Usage: scripts/coverage.sh [min-line-percent]   (default 90)
set -euo pipefail

export PATH="$HOME/.cargo/bin:$PATH"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

min="${1:-90}"
cargo llvm-cov --package app-core --summary-only --fail-under-lines "$min"
