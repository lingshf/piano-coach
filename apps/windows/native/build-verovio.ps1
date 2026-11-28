# Builds Verovio (unmodified upstream source, LGPL-3.0) as a separate verovio.dll for P/Invoke.
# Output: apps/windows/native/out/{verovio.dll, data/, license files}. The app copies it next to its exe.
# To relink with a modified Verovio, point -Repo/-Tag at it and rebuild; the app loads any
# verovio.dll exposing tools/c_wrapper.h.
param(
    [string]$Tag = "version-6.4.1",
    [string]$Repo = "https://github.com/rism-digital/verovio.git",
    [string]$Config = "Release"
)
$ErrorActionPreference = "Stop"
$root = $PSScriptRoot
$src = Join-Path $root "build\verovio-src"
$bld = Join-Path $root "build\cmake"
$out = Join-Path $root "out"

if (-not (Test-Path (Join-Path $src "cmake\CMakeLists.txt"))) {
    git clone --quiet --depth 1 --branch $Tag $Repo $src
    if ($LASTEXITCODE) { throw "git clone failed" }
}

if (-not (Get-Command cmake -ErrorAction SilentlyContinue)) {
    $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
    $vs = & $vswhere -latest -products * -property installationPath
    $env:PATH = "$vs\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin;$env:PATH"
}

# Upstream's add_definitions(-DCMAKE_WINDOWS_EXPORT_ALL_SYMBOLS) does not export anything, so set the CMake variable.
cmake -S (Join-Path $src "cmake") -B $bld -A x64 `
    -DBUILD_AS_LIBRARY=ON `
    -DNO_HUMDRUM_SUPPORT=ON `
    -DCMAKE_WINDOWS_EXPORT_ALL_SYMBOLS=ON `
    "-DCMAKE_CXX_FLAGS=/DWIN32 /D_WINDOWS /GR /EHsc /MP"
if ($LASTEXITCODE) { throw "cmake configure failed" }
cmake --build $bld --config $Config --parallel
if ($LASTEXITCODE) { throw "cmake build failed" }

New-Item -ItemType Directory -Force $out | Out-Null
Copy-Item (Join-Path $bld "$Config\verovio.dll") $out -Force
Remove-Item (Join-Path $out "data") -Recurse -Force -ErrorAction SilentlyContinue
Copy-Item (Join-Path $src "data") (Join-Path $out "data") -Recurse
foreach ($f in "COPYING", "COPYING.LESSER", "LICENSE", "LICENSE.txt") {
    $p = Join-Path $src $f
    if (Test-Path $p) { Copy-Item $p (Join-Path $out "verovio-$f") -Force }
}
Set-Content (Join-Path $out "verovio-source.txt") "Verovio $Tag, unmodified source: $Repo (tag $Tag)"
Write-Host "verovio.dll ->" $out
