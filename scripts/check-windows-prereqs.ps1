<#
.SYNOPSIS
    Read-only prerequisite checker for building this repository on Windows.

.DESCRIPTION
    Audits everything `just build-windows`, the WinUI 3 app, the ViewModel
    tests and (optionally) the Android build need, and prints a fix for each
    missing item. Nothing is installed or changed.

    Exits 0 when every required tool is present, 1 otherwise. Warnings
    (optional or recommended tools) never fail the run.

    Written for Windows PowerShell 5.1 (the shell `just` uses on Windows), so
    it avoids PowerShell 7-only syntax such as `??`, ternaries and `&&`, and
    stays pure ASCII because 5.1 reads BOM-less files as ANSI.

.PARAMETER SkipAndroid
    Check only the Rust + Windows toolchain, not the Android SDK/NDK/JDK.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts\check-windows-prereqs.ps1

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts\check-windows-prereqs.ps1 -SkipAndroid
#>
[CmdletBinding()]
param(
    [switch]$SkipAndroid
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RepoRoot = Split-Path -Parent $PSScriptRoot
$script:MissingCount = 0
$script:WarnCount = 0
$script:Hints = New-Object System.Collections.Generic.List[string]

# Windows 10 1809: TargetPlatformMinVersion of the WinUI project.
$MinWindowsBuild = 17763
# uniffi-bindgen-cs release line that matches UniFFI 0.32 (see README).
$BindgenCsVersion = '0.12.'
$BindgenCsInstall = 'cargo install uniffi-bindgen-cs --git https://github.com/NordSecurity/uniffi-bindgen-cs --tag v0.12.0+v0.32.0 --locked'

# Make rustup/cargo tools detectable even if this shell's PATH predates their
# install; only this process's PATH changes, never the user's settings.
$CargoHome = if ($env:CARGO_HOME) { $env:CARGO_HOME } else { Join-Path $env:USERPROFILE '.cargo' }
$CargoBin = Join-Path $CargoHome 'bin'
if (Test-Path $CargoBin) { $env:PATH = "$CargoBin;$env:PATH" }

<#
.SYNOPSIS
    Prints a passing check.
#>
function Write-Ok([string]$Message) {
    Write-Host "  [OK]      $Message" -ForegroundColor Green
}

<#
.SYNOPSIS
    Prints a non-fatal warning and counts it for the summary.
#>
function Write-Warn([string]$Message) {
    Write-Host "  [WARN]    $Message" -ForegroundColor Yellow
    $script:WarnCount++
}

<#
.SYNOPSIS
    Prints a missing requirement, counts it, and records an optional fix hint.
.PARAMETER Message
    What is missing.
.PARAMETER Hint
    Command or URL that fixes it; listed again in the summary.
#>
function Write-Missing([string]$Message, [string]$Hint = '') {
    Write-Host "  [MISSING] $Message" -ForegroundColor Red
    $script:MissingCount++
    if ($Hint) { $script:Hints.Add("$Message -> $Hint") }
}

<#
.SYNOPSIS
    Prints a section heading.
#>
function Write-Section([string]$Title) {
    Write-Host ''
    Write-Host "--- $Title ---"
}

<#
.SYNOPSIS
    True when an executable (or cmdlet/alias) named $Name is on PATH.
#>
function Test-Tool([string]$Name) {
    return [bool](Get-Command $Name -ErrorAction SilentlyContinue)
}

<#
.SYNOPSIS
    Runs a native command and returns its combined output as trimmed text.
.DESCRIPTION
    Returns $null when the command is missing, throws, or exits non-zero.
    Stderr is merged in because tools such as `java -version` print there.
    The error preference is relaxed locally because Windows PowerShell 5.1
    turns native stderr lines into terminating errors under 'Stop'.
.PARAMETER Exe
    Executable name or full path.
.PARAMETER Arguments
    Arguments passed verbatim.
#>
function Get-CommandOutput([string]$Exe, [string[]]$Arguments = @()) {
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $lines = & $Exe @Arguments 2>&1 | ForEach-Object { "$_" }
        if ($LASTEXITCODE -ne 0) { return $null }
        return (($lines | Where-Object { $_ }) -join "`n").Trim()
    }
    catch {
        # Intentionally mapped to $null: every caller reports a missing or
        # broken tool as [MISSING]/[WARN] with a fix, which is the point here.
        return $null
    }
    finally {
        $ErrorActionPreference = $previous
    }
}

<#
.SYNOPSIS
    Returns the first line of a string (or '' for $null).
#>
function Get-FirstLine([string]$Text) {
    if (-not $Text) { return '' }
    return ($Text -split "`n")[0].Trim()
}

<#
.SYNOPSIS
    Checks the Windows build, CPU architecture, long-path support and winget.
#>
function Test-WindowsHost {
    Write-Section '1. Windows'
    $build = [Environment]::OSVersion.Version.Build
    if ($build -ge $MinWindowsBuild) {
        Write-Ok "Windows build $build (needs $MinWindowsBuild+ / Windows 10 1809)"
    }
    else {
        Write-Missing "Windows 10 1809 (build $MinWindowsBuild) or newer; found build $build" 'Update Windows'
    }

    if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') {
        Write-Warn 'ARM64 host: just build-windows produces only the x64 app_core.dll (runs under emulation)'
    }
    else {
        Write-Ok "Architecture: $env:PROCESSOR_ARCHITECTURE"
    }

    # Deep Cargo/Gradle/NuGet output paths can exceed MAX_PATH (260 chars).
    $fs = Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' -ErrorAction SilentlyContinue
    if ($fs -and ($fs.PSObject.Properties.Name -contains 'LongPathsEnabled') -and $fs.LongPathsEnabled -eq 1) {
        Write-Ok 'Long paths enabled'
    }
    else {
        Write-Warn 'Long paths disabled; deep build paths may fail. Fix (admin): Set-ItemProperty HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem LongPathsEnabled 1'
    }

    if (Test-Tool 'winget') { Write-Ok 'Package manager: winget' }
    else { Write-Warn 'winget not found; install "App Installer" from the Microsoft Store to use the winget hints below' }

    if (Test-Tool 'git') { Write-Ok "git: $(Get-CommandOutput 'git' @('--version'))" }
    else { Write-Missing 'git' 'winget install --id Git.Git -e' }
}

<#
.SYNOPSIS
    Checks the MSVC linker, a Windows SDK and the Visual Studio WinUI workload.
.DESCRIPTION
    The x86_64-pc-windows-msvc Rust target links with MSVC's link.exe against
    Windows SDK import libraries, so both are required even for CLI builds.
    The WinUI workload only matters for working in Visual Studio itself.
#>
function Test-VisualStudio {
    Write-Section '2. Visual Studio / MSVC Build Tools'
    $vsUrl = 'https://visualstudio.microsoft.com/downloads/ (workload: "Desktop development with C++"; recommended: "WinUI application development")'
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (-not (Test-Path $vswhere)) {
        Write-Missing 'Visual Studio or Build Tools (vswhere.exe not found)' $vsUrl
        return
    }

    $vcArgs = @('-latest', '-products', '*', '-requires', 'Microsoft.VisualStudio.Component.VC.Tools.x86.x64', '-property', 'installationPath')
    $vcPath = Get-CommandOutput $vswhere $vcArgs
    if ($vcPath) { Write-Ok "MSVC x64 build tools: $(Get-FirstLine $vcPath)" }
    else { Write-Missing 'MSVC v14x x64/x86 build tools (Rust msvc linker)' $vsUrl }

    $sdkLibRoot = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\Lib'
    $sdks = @()
    if (Test-Path $sdkLibRoot) {
        $sdks = @(Get-ChildItem $sdkLibRoot -Directory |
            Where-Object { Test-Path (Join-Path $_.FullName 'um\x64\kernel32.lib') } |
            Sort-Object { [version]$_.Name } -Descending)
    }
    if ($sdks.Count -gt 0) { Write-Ok "Windows SDK libraries: $($sdks[0].Name)" }
    else { Write-Missing 'Windows 10/11 SDK (x64 import libraries)' $vsUrl }

    $winuiArgs = @('-latest', '-products', '*', '-requires', 'Microsoft.VisualStudio.ComponentGroup.WindowsAppSDK.Cs', '-property', 'displayName')
    $winui = Get-CommandOutput $vswhere $winuiArgs
    if ($winui) { Write-Ok "WinUI application development: $(Get-FirstLine $winui)" }
    else { Write-Warn 'Visual Studio "WinUI application development" workload not found (needed for XAML editing/F5 in VS; dotnet CLI builds work without it)' }
}

<#
.SYNOPSIS
    Checks rustup, rustc (host and origin) and the required Rust targets.
#>
function Test-Rust {
    Write-Section '3. Rust (rustup) & Targets'
    if (Test-Tool 'rustup') { Write-Ok "rustup: $(Get-FirstLine (Get-CommandOutput 'rustup' @('--version')))" }
    else { Write-Missing 'rustup' 'winget install --id Rustlang.Rustup -e' }

    $rustc = Get-Command 'rustc' -ErrorAction SilentlyContinue
    if ($rustc) {
        Write-Ok "rustc: $(Get-CommandOutput 'rustc' @('--version')) ($($rustc.Source))"
        if (-not $rustc.Source.StartsWith($CargoBin, [StringComparison]::OrdinalIgnoreCase)) {
            Write-Warn "rustc comes from $($rustc.Source), not rustup ($CargoBin); rust-toolchain.toml will be ignored"
        }
        $verbose = Get-CommandOutput 'rustc' @('-vV')
        $hostLine = ($verbose -split "`n") | Where-Object { $_ -like 'host:*' } | Select-Object -First 1
        if ($hostLine -and $hostLine -like '*-msvc') { Write-Ok "Rust $hostLine" }
        else { Write-Warn "Rust $hostLine is not MSVC; run: rustup default stable-msvc" }
    }
    else {
        Write-Missing 'rustc' 'Install via rustup'
    }

    if (-not (Test-Tool 'rustup')) { return }
    $targets = @('x86_64-pc-windows-msvc')
    if (-not $SkipAndroid) { $targets += @('aarch64-linux-android', 'x86_64-linux-android') }
    # Run from the repo so the pinned toolchain in rust-toolchain.toml is the one inspected.
    Push-Location $RepoRoot
    try { $installed = @((Get-CommandOutput 'rustup' @('target', 'list', '--installed')) -split "`n") }
    finally { Pop-Location }
    $absent = @($targets | Where-Object { $installed -notcontains $_ })
    foreach ($target in $targets) {
        if ($absent -contains $target) { Write-Missing "Rust target: $target" }
        else { Write-Ok "Rust target: $target" }
    }
    if ($absent.Count -gt 0) { $script:Hints.Add("Rust targets -> rustup target add $($absent -join ' ')") }
}

<#
.SYNOPSIS
    Checks just, the .NET SDK selected by apps/windows/global.json and
    uniffi-bindgen-cs.
#>
function Test-BuildTools {
    Write-Section '4. Build Tools (.NET, just, C# bindings)'
    if (Test-Tool 'just') { Write-Ok "just: $(Get-CommandOutput 'just' @('--version'))" }
    else { Write-Missing 'just' 'winget install --id Casey.Just -e' }

    $dotnetHint = 'winget install --id Microsoft.DotNet.SDK.11 -e'
    if (Test-Tool 'dotnet') {
        # `dotnet --version` resolves the SDK through global.json in the current
        # directory, so it fails exactly when apps/windows cannot build.
        Push-Location (Join-Path $RepoRoot 'apps\windows')
        try { $sdk = Get-CommandOutput 'dotnet' @('--version') }
        finally { Pop-Location }
        if ($sdk -and $sdk.StartsWith('11.')) { Write-Ok ".NET SDK (via apps/windows/global.json): $sdk" }
        else { Write-Missing '.NET 11 SDK matching apps/windows/global.json (11.0.100+)' $dotnetHint }
    }
    else {
        Write-Missing '.NET 11 SDK (dotnet not on PATH)' $dotnetHint
    }

    if (Test-Tool 'uniffi-bindgen-cs') {
        $bindgen = Get-CommandOutput 'uniffi-bindgen-cs' @('--version')
        if ($bindgen -and $bindgen.Contains($BindgenCsVersion)) { Write-Ok "uniffi-bindgen-cs: $bindgen" }
        else { Write-Missing "uniffi-bindgen-cs $($BindgenCsVersion)x for UniFFI 0.32 (found: $bindgen)" $BindgenCsInstall }
    }
    else {
        Write-Missing 'uniffi-bindgen-cs' $BindgenCsInstall
    }
}

<#
.SYNOPSIS
    Checks optional quality/security tools used by `just check`,
    `just security` and the pre-commit hook. Only ever warns.
#>
function Test-QualityTools {
    Write-Section '5. Quality & Security Tools (optional)'
    # `python3` may be the Microsoft Store stub, which exits non-zero when run.
    $python = Get-CommandOutput 'python3' @('--version')
    if ($python) { Write-Ok "python3: $python" }
    else { Write-Warn 'python3 not runnable (needed by scripts/check-hygiene.py and the pre-commit hook): https://www.python.org/downloads/windows/' }

    if (Test-Tool 'gitleaks') { Write-Ok "gitleaks: $(Get-CommandOutput 'gitleaks' @('version'))" }
    else { Write-Warn 'gitleaks not found (secret scanning): winget install --id Gitleaks.Gitleaks -e' }

    if (Test-Tool 'cargo-deny') { Write-Ok "cargo-deny: $(Get-CommandOutput 'cargo' @('deny', '--version'))" }
    else { Write-Warn 'cargo-deny not found (supply-chain checks): cargo install cargo-deny --locked' }
}

<#
.SYNOPSIS
    Returns the Android SDK directory Gradle would use, or the default path.
#>
function Get-AndroidSdkDir {
    if ($env:ANDROID_HOME) { return $env:ANDROID_HOME }
    if ($env:ANDROID_SDK_ROOT) { return $env:ANDROID_SDK_ROOT }
    return (Join-Path $env:LOCALAPPDATA 'Android\Sdk')
}

<#
.SYNOPSIS
    Returns the ANDROID_NDK_HOME value from the environment or the git-ignored
    repo-root .env file (loaded by `set dotenv-load` in the justfile).
#>
function Get-NdkHomeSetting {
    if ($env:ANDROID_NDK_HOME) { return $env:ANDROID_NDK_HOME }
    $envFile = Join-Path $RepoRoot '.env'
    if (-not (Test-Path $envFile)) { return '' }
    $line = Get-Content $envFile | Where-Object { $_ -match '^ANDROID_NDK_HOME=' } | Select-Object -Last 1
    if ($line) { return ($line -replace '^ANDROID_NDK_HOME=', '').Trim() }
    return ''
}

<#
.SYNOPSIS
    Returns the newest installed NDK version folder name, or '' if none.
#>
function Get-LatestNdk([string]$SdkDir) {
    $ndkRoot = Join-Path $SdkDir 'ndk'
    if (-not (Test-Path $ndkRoot)) { return '' }
    $versions = @(Get-ChildItem $ndkRoot -Directory | Where-Object { $_.Name -match '^\d+(\.\d+)+$' } |
        Sort-Object { [version]$_.Name } -Descending)
    if ($versions.Count -eq 0) { return '' }
    return $versions[0].Name
}

<#
.SYNOPSIS
    Checks JDK 25 (Gradle wrapper and jvmToolchain(25)) and cargo-ndk.
#>
function Test-AndroidJdk {
    $jdkHint = 'winget install --id EclipseAdoptium.Temurin.25.JDK -e'
    $java = 'java'
    if ($env:JAVA_HOME) { $java = Join-Path $env:JAVA_HOME 'bin\java.exe' }
    $javaVersion = Get-CommandOutput $java @('-version')
    if ($javaVersion -match 'version "25') {
        Write-Ok "JDK 25: $(Get-FirstLine $javaVersion)"
    }
    elseif ($javaVersion) {
        Write-Missing "JDK 25 (JAVA_HOME/PATH has: $(Get-FirstLine $javaVersion))" "$jdkHint, then point JAVA_HOME at it"
    }
    else {
        Write-Missing 'JDK 25' $jdkHint
    }

    if (Test-Tool 'cargo-ndk') { Write-Ok "cargo-ndk: $(Get-CommandOutput 'cargo' @('ndk', '--version'))" }
    else { Write-Missing 'cargo-ndk' 'cargo install cargo-ndk --locked' }
}

<#
.SYNOPSIS
    Checks the Android SDK, platform 37.1, build tools, NDK and the settings
    `just build-android` and Gradle use to find them.
#>
function Test-AndroidSdk {
    $sdkDir = Get-AndroidSdkDir
    if (Test-Path $sdkDir) { Write-Ok "Android SDK dir: $sdkDir" }
    else { Write-Missing "Android SDK ($sdkDir)" 'Install via Android Studio: https://developer.android.com/studio' }

    $sdkManager = Join-Path $sdkDir 'cmdline-tools\latest\bin\sdkmanager.bat'
    if (Test-Path $sdkManager) { Write-Ok "sdkmanager: $sdkManager" }
    else { Write-Warn "sdkmanager not found at $sdkManager (optional if you manage the SDK in Android Studio)" }

    # compileSdk is Android 17's minor release 37.1; AGP 9.5 defaults to Build Tools 36.0.0.
    if (Test-Path (Join-Path $sdkDir 'platforms\android-37.1')) { Write-Ok 'Android Platform: android-37.1' }
    else { Write-Missing 'Android Platform API 37.1' 'sdkmanager "platforms;android-37.1"' }
    if (Test-Path (Join-Path $sdkDir 'build-tools\36.0.0')) { Write-Ok 'Android Build Tools: 36.0.0' }
    else { Write-Missing 'Android Build Tools 36.0.0' 'sdkmanager "build-tools;36.0.0"' }

    $ndk = Get-LatestNdk $sdkDir
    if ($ndk) { Write-Ok "Android NDK: $ndk" }
    else { Write-Missing 'Android NDK' 'sdkmanager --list | findstr ndk;  then  sdkmanager "ndk;<version>"' }

    $ndkHome = Get-NdkHomeSetting
    $envFile = Join-Path $RepoRoot '.env'
    if ($ndkHome -and (Test-Path $ndkHome)) { Write-Ok "ANDROID_NDK_HOME: $ndkHome" }
    elseif ($ndkHome) { Write-Missing "ANDROID_NDK_HOME points to a missing directory ($ndkHome)" "Fix ANDROID_NDK_HOME in $envFile" }
    elseif ($ndk) { Write-Missing 'ANDROID_NDK_HOME (needed by just build-android)' "Add ANDROID_NDK_HOME=$(Join-Path $sdkDir "ndk\$ndk") to $envFile" }
    else { Write-Missing 'ANDROID_NDK_HOME (needed by just build-android)' "Install an NDK first, then set it in $envFile" }

    if ($env:ANDROID_HOME -or (Test-Path (Join-Path $RepoRoot 'apps\android\local.properties'))) {
        Write-Ok 'Gradle can locate the SDK (ANDROID_HOME or apps/android/local.properties)'
    }
    else {
        # local.properties is Java-properties syntax: backslashes must be escaped.
        $escaped = $sdkDir -replace '\\', '\\'
        Write-Warn "Neither ANDROID_HOME nor apps/android/local.properties is set; CLI Gradle builds will fail. Add 'sdk.dir=$escaped' to apps\android\local.properties"
    }
}

<#
.SYNOPSIS
    Prints the totals and collected fix hints; returns the process exit code.
#>
function Write-Summary {
    Write-Host ''
    Write-Host "=== Summary: $script:MissingCount missing, $script:WarnCount warning(s) ==="
    if ($script:Hints.Count -gt 0) {
        Write-Host ''
        Write-Host 'Suggested fixes:'
        foreach ($hint in $script:Hints) { Write-Host "  - $hint" }
    }
    if ($script:MissingCount -gt 0) { return 1 }
    return 0
}

Write-Host "=== Windows Prerequisite Audit (PowerShell $($PSVersionTable.PSVersion)) ==="
Test-WindowsHost
Test-VisualStudio
Test-Rust
Test-BuildTools
Test-QualityTools
if (-not $SkipAndroid) {
    Write-Section '6. Android Toolchain'
    Test-AndroidJdk
    Test-AndroidSdk
}
exit (Write-Summary)
