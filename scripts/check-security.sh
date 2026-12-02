#!/usr/bin/env bash
# Supply-chain and secret checks: cargo-deny, NuGet audit, gitleaks.
# Usage: scripts/check-security.sh   (exit 1 on any finding)
set -euo pipefail

export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.dotnet:$PATH"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

echo "== cargo deny"
cargo deny check

echo "== gitleaks"
gitleaks detect --source . --no-banner --redact

if command -v dotnet >/dev/null 2>&1; then
  echo "== NuGet vulnerabilities (test project; restore of the WinUI app audits it on Windows)"
  out="$(dotnet list apps/windows/MyApp.WinUI.Tests package --vulnerable --include-transitive)"
  printf '%s\n' "$out"
  if printf '%s\n' "$out" | grep -Eq '^[[:space:]]*>.*(Low|Moderate|High|Critical)'; then
    echo "Vulnerable NuGet packages detected" >&2
    exit 1
  fi
else
  echo "== dotnet not installed; skipping NuGet audit"
fi
