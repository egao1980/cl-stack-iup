# Build the shared IUP core library from source into lib/windows-amd64/.
# Windows amd64 (Win32 driver, static CRT). Linux and macOS: use build-iup.sh.
# Usage: .\scripts\build-iup.ps1
# Env: IUP_VERSION (default 4.0.0; must be the VERSION of the pinned commit),
#      DEST_DIR (where the library is staged; default lib\windows-amd64),
#      BUILD_DIR (work directory; default build)
# Needs: git, cmake, Visual Studio Build Tools (cl). Ninja is used when it is
#        on PATH, else the Visual Studio generator.
$ErrorActionPreference = "Stop"

# The pin. IUP's C sources are iup/external of gen2brain/iup-go at this commit
# (tag iup/v0.40.0). The prebuilt binaries of iup/libs are never fetched.
$IupRepository = "https://github.com/gen2brain/iup-go"
$IupCommit = "a03fb31e19da965695760da8c3fdab20c9bab319"
$IupSourcePath = "iup/external"

$Root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$IupVersion = if ($env:IUP_VERSION) { $env:IUP_VERSION } else { "4.0.0" }
$Os = "windows"
$Arch = "amd64"
$Backend = "win32"
$Work = if ($env:BUILD_DIR) { $env:BUILD_DIR } else { Join-Path $Root "build" }
$Out = if ($env:DEST_DIR) { $env:DEST_DIR } else { Join-Path $Root "lib\$Os-$Arch" }
$Checkout = Join-Path $Work "iup-go"
$Build = Join-Path $Work "iup-$IupVersion-$Os-$Arch"
$Src = Join-Path $Checkout $IupSourcePath
$Staged = "iup.dll"

function Invoke-Native {
  # Run a program and stop on a non-zero exit code.
  param([string]$Program, [string[]]$Arguments)
  & $Program @Arguments
  if ($LASTEXITCODE -ne 0) { throw "$Program $($Arguments -join ' ') failed with exit code $LASTEXITCODE" }
}

New-Item -ItemType Directory -Force -Path $Work | Out-Null
New-Item -ItemType Directory -Force -Path $Out | Out-Null

# Fetch: one commit, sparse to iup/external, blobs on demand. Nothing of
# iup/libs is downloaded.
$head = ""
if (Test-Path (Join-Path $Checkout ".git")) {
  $head = (& git -C $Checkout rev-parse HEAD 2>$null)
}
if ($head -ne $IupCommit) {
  Write-Host "==> fetch $IupRepository at $IupCommit ($IupSourcePath)"
  if (Test-Path $Checkout) { Remove-Item -Recurse -Force $Checkout }
  Invoke-Native git @("init", "-q", $Checkout)
  Invoke-Native git @("-C", $Checkout, "remote", "add", "origin", $IupRepository)
  Invoke-Native git @("-C", $Checkout, "config", "core.autocrlf", "false")
  Invoke-Native git @("-C", $Checkout, "sparse-checkout", "set", "--cone", $IupSourcePath)
  Invoke-Native git @("-C", $Checkout, "fetch", "--depth", "1", "--filter=blob:none", "origin", $IupCommit)
  Invoke-Native git @("-C", $Checkout, "checkout", "-q", "FETCH_HEAD")
}

$head = (& git -C $Checkout rev-parse HEAD)
if ($head -ne $IupCommit) {
  throw "the checkout is at $head, not at the pinned $IupCommit"
}
$version = (Get-Content (Join-Path $Src "VERSION") -Raw).Trim()
if ($version -ne $IupVersion) {
  throw "$IupSourcePath/VERSION is $version, not $IupVersion"
}
if (Test-Path (Join-Path $Checkout "iup\libs")) {
  throw "iup/libs (prebuilt binaries) is in the checkout: the sparse fetch failed"
}

# Our patches to the pinned source (patches/*.patch, in name order), so every
# platform builds the same tree. A patch already applied is left alone.
foreach ($patch in @(Get-ChildItem -File -Filter '*.patch' -Path (Join-Path $Root 'patches') -ErrorAction SilentlyContinue | Sort-Object Name)) {
  & git -C $Checkout apply --reverse --check $patch.FullName 2>$null
  if ($LASTEXITCODE -eq 0) { continue }
  Write-Host "==> apply $($patch.Name)"
  Invoke-Native git @("-C", $Checkout, "apply", $patch.FullName)
}

$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
if (Test-Path $vswhere) {
  $vsPath = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 `
    -property installationPath
  if ($vsPath) {
    $devCmd = Join-Path $vsPath "Common7\Tools\VsDevCmd.bat"
    if (Test-Path $devCmd) {
      Write-Host "==> enter VS x64 env via VsDevCmd.bat"
      cmd /c "`"$devCmd`" -arch=amd64 -host_arch=amd64 && set" | ForEach-Object {
        if ($_ -match '^(.*?)=(.*)$') { Set-Item -Path "env:$($matches[1])" -Value $matches[2] }
      }
    }
  }
}

if (-not (Get-Command cmake -ErrorAction SilentlyContinue)) {
  throw "cmake not found"
}

Write-Host "==> cmake/build IUP $IupVersion ($Backend) -> $Out"
if (Test-Path $Build) { Remove-Item -Recurse -Force $Build }
# Core library only: the IUP_BUILD_* options are off by default and stay off.
# Static CRT: the DLL needs system DLLs only, no VC++ runtime.
$configure = @(
  "-S", $Src, "-B", $Build,
  "-DCMAKE_BUILD_TYPE=Release",
  "-DBUILD_SHARED_LIBS=ON",
  "-DIUP_BACKEND=$Backend",
  "-DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded",
  "-DIUP_BUILD_CTRL=OFF",
  "-DIUP_BUILD_GL=OFF",
  "-DIUP_BUILD_WEB=OFF",
  "-DIUP_BUILD_PLOT=OFF",
  "-DIUP_BUILD_MEDIA=OFF",
  "-DIUP_BUILD_EXAMPLES=OFF"
)
if (Get-Command ninja -ErrorAction SilentlyContinue) {
  $configure += @("-G", "Ninja", "-DCMAKE_C_COMPILER=cl", "-DCMAKE_CXX_COMPILER=cl")
} else {
  $configure += @("-A", "x64")
}
Invoke-Native cmake $configure
Invoke-Native cmake @("--build", $Build, "--config", "Release")

Write-Host "==> stage $Staged into $Out"
$built = @(
  (Join-Path $Build $Staged),
  (Join-Path $Build "Release\$Staged"),
  (Join-Path $Build "bin\$Staged"),
  (Join-Path $Build "bin\Release\$Staged")
) | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $built) {
  Get-ChildItem -Recurse $Build -Filter *.dll -ErrorAction SilentlyContinue | Format-Table FullName
  throw "$Staged not found under $Build"
}
Copy-Item $built (Join-Path $Out $Staged) -Force

# The static CRT flag must have taken: no VC++ runtime or UCRT import.
if (Get-Command dumpbin -ErrorAction SilentlyContinue) {
  $imports = & dumpbin /nologo /dependents (Join-Path $Out $Staged)
  $runtime = $imports | Where-Object { $_ -match '(?i)vcruntime|msvcp|api-ms-win-crt|ucrtbase' }
  if ($runtime) {
    throw "$Staged imports the C runtime ($(($runtime | ForEach-Object { $_.Trim() }) -join ', ')): the static CRT flag was not applied"
  }
  $exports = & dumpbin /nologo /exports (Join-Path $Out $Staged)
  # Every function the vendored headers declare must be there.
  $exported = @($exports | ForEach-Object { if ($_ -match '\s(Iup\w+)\s*$') { $matches[1] } })
  $declared = foreach ($header in 'iup.h', 'iupdraw.h') {
    Get-Content (Join-Path $Root "vendor\iup\include\$header") |
      ForEach-Object { if ($_ -match '^IUP_API .*[ *](Iup\w+)\s*\(') { $matches[1] } }
  }
  $missing = @($declared | Where-Object { $_ -notin $exported })
  if ($missing) { throw "$Staged does not export $($missing -join ' ')" }
}

Write-Host "==> staged:"
Get-ChildItem $Out | Format-Table Name, Length
Write-Host "OK: IUP $IupVersion ($Backend) -> $Os/$Arch"
