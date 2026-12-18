#requires -Version 7.0
<#
.SYNOPSIS
Stage the installer payload: the kwxFortran SDK plus a pruned gfortran + clang
toolchain, CMake and Ninja, ready for installer\kwxFortran.iss.

.DESCRIPTION
Run in MSYS2 (GitHub Actions windows runner has C:\msys64). Reads:
  -SdkDir     extracted kwxfortran-win-clang-Release.tar.xz
  -StageDir   output directory handed to ISCC as StageDir

The toolchain is pruned from the MSYS2 installation:
  clang64: compiler drivers, linker, LLVM/clang DLLs, libc++ runtime archives,
           clang resource directory, include/c++ and the Windows SDK headers.
           Static libclang*/libLLVM*/liblld* archives are excluded — nothing at
           build time links them (only the shared DLLs are loaded).
  ucrt64:  gfortran driver, GCC sub-tools (f951, cc1, etc.), glibc runtime
           archives, the Windows SDK headers and the binutils assembler.
  tools:   cmake (bin + share/cmake-*), ninja.
The exact package file lists come from `pacman -Ql`, so the staged tree matches
the packages that supplied the precompiled .mod files.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$SdkDir,
    [Parameter(Mandatory)][string]$StageDir,
    [string]$MsysRoot = 'C:\msys64'
)

$ErrorActionPreference = 'Stop'

function Write-Step([string]$text) { Write-Host "==> $text" }

$msysBash = Join-Path $MsysRoot 'usr\bin\bash.exe'
$pacman = Join-Path $MsysRoot 'usr\bin\pacman.exe'
if (-not (Test-Path $msysBash)) { throw "MSYS2 not found at $MsysRoot." }

# ---- package lists ---------------------------------------------------------
# The exact sets the local build lane uses (docs/sdk.md, build.yml).
$clangPackages = @(
    'mingw-w64-clang-x86_64-clang',
    'mingw-w64-clang-x86_64-clang-libs',
    'mingw-w64-clang-x86_64-lld',
    'mingw-w64-clang-x86_64-llvm-libs',
    'mingw-w64-clang-x86_64-libc++',
    'mingw-w64-clang-x86_64-compiler-rt',
    'mingw-w64-clang-x86_64-libunwind',
    'mingw-w64-clang-x86_64-winpthreads',
    'mingw-w64-clang-x86_64-crt',
    'mingw-w64-clang-x86_64-headers',
    'mingw-w64-clang-x86_64-cc-libs',
    'mingw-w64-clang-x86_64-libwinpthread',
    'mingw-w64-clang-x86_64-libiconv',
    'mingw-w64-clang-x86_64-libffi',
    'mingw-w64-clang-x86_64-zlib',
    'mingw-w64-clang-x86_64-zstd',
    'mingw-w64-clang-x86_64-libxml2',
    'mingw-w64-clang-x86_64-gettext-runtime'
)
$ucrtPackages = @(
    'mingw-w64-ucrt-x86_64-gcc-fortran',
    'mingw-w64-ucrt-x86_64-gcc-libgfortran',
    'mingw-w64-ucrt-x86_64-gcc',
    'mingw-w64-ucrt-x86_64-binutils',
    'mingw-w64-ucrt-x86_64-cc-libs',
    'mingw-w64-ucrt-x86_64-crt',
    'mingw-w64-ucrt-x86_64-headers',
    'mingw-w64-ucrt-x86_64-winpthreads',
    'mingw-w64-ucrt-x86_64-libwinpthread',
    'mingw-w64-ucrt-x86_64-gettext-runtime',
    'mingw-w64-ucrt-x86_64-libiconv',
    'mingw-w64-ucrt-x86_64-zlib',
    'mingw-w64-ucrt-x86_64-zstd',
    'mingw-w64-ucrt-x86_64-gmp',
    'mingw-w64-ucrt-x86_64-mpfr',
    'mingw-w64-ucrt-x86_64-mpc',
    'mingw-w64-ucrt-x86_64-isl',
    'mingw-w64-ucrt-x86_64-tzdata',
    'mingw-w64-ucrt-x86_64-windows-default-manifest'
)

function Get-PackageFiles([string[]]$packages, [string]$prefix) {
    # pacman -Ql prints "<pkg> <path>" with MSYS paths; convert to Windows paths.
    $lines = & $pacman -Ql @packages 2>$null
    if ($LASTEXITCODE -ne 0) { throw "pacman -Ql failed for: $($packages -join ', ')" }
    $files = foreach ($line in $lines) {
        $parts = $line -split '\s+', 2
        if ($parts.Count -ne 2) { continue }
        $msysPath = $parts[1]
        if (-not $msysPath.StartsWith($prefix)) { continue }
        $rel = $msysPath.Substring($prefix.Length).TrimStart('/')
        $full = Join-Path $MsysRoot (($prefix.TrimStart('/')) + '/' + $rel)
        if (Test-Path -LiteralPath $full -PathType Leaf) { $full }
    }
    return $files
}

function Copy-FilesInto([string[]]$files, [string]$msysPrefix, [string]$destRoot, [scriptblock]$filter) {
    $prefixRel = $msysPrefix.TrimStart('/')
    $copied = 0
    $bytes = 0
    foreach ($file in $files) {
        if ($filter -and -not (& $filter $file)) { continue }
        $winPrefix = Join-Path $MsysRoot $prefixRel
        $rel = $file.Substring($winPrefix.Length).TrimStart('\')
        $dest = Join-Path $destRoot $rel
        $destDir = Split-Path -Parent $dest
        if (-not (Test-Path -LiteralPath $destDir)) { New-Item -ItemType Directory -Force -Path $destDir | Out-Null }
        Copy-Item -LiteralPath $file -Destination $dest -Force
        $copied++
        $bytes += (Get-Item -LiteralPath $file).Length
    }
    Write-Host ("  {0} files, {1:N1} MB" -f $copied, ($bytes / 1MB))
}

function New-Stage([string]$dir) {
    if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
}

if (-not (Test-Path -LiteralPath $SdkDir)) { throw "SdkDir not found: $SdkDir" }
if (-not (Test-Path -LiteralPath (Join-Path $SdkDir 'lib\cmake\kwxFortran\kwxFortranConfig.cmake'))) {
    throw "SdkDir does not look like a kwxFortran SDK (missing lib\cmake\kwxFortran\kwxFortranConfig.cmake): $SdkDir"
}

Write-Step "Staging SDK"
$sdkDest = Join-Path $StageDir 'sdk'
New-Stage $sdkDest
Copy-Item -Path (Join-Path $SdkDir '*') -Destination $sdkDest -Recurse -Force

# ---- clang64 ---------------------------------------------------------------
Write-Step 'Collecting clang64 files'
$clangFiles = Get-PackageFiles $clangPackages '/clang64/'
Write-Host ("  {0} files in packages" -f $clangFiles.Count)

# Exclusions: static LLVM/clang/lld archives are huge and nothing at build time
# links them; dev headers other than the Windows SDK + C++ headers are unused.
# The LLVM/clang .dll drivers load and libclang_rt.builtins (the compiler-rt
# builtins the linker always supplies) must stay.
$clangExclude = '^(libclang[A-Z]|libclang\.a$|libLLVM|liblld|libLTO|libRemarks|libclang-cpp\.dll\.a$|liborca|liborc|libomp|libclang_rt\.(asan|fuzzer|ubsan|stats|profile))'
$clangFilter = {
    param($f)
    $name = Split-Path -Leaf $f
    if ($name -match '\.dll\.a$') { return $false }
    if ($name -match '\.a$' -and $name -match $clangExclude) { return $false }
    if ($name -match '\.(pdb|lib|exp|la|m4|pc|cmake|hpp|py)$') { return $false }
    if ($f -match '\\lib\\cmake\\') { return $false }
    if ($f -match '\\lib\\python') { return $false }
    if ($f -match '\\lib\\tcl') { return $false }
    if ($f -match '\\lib\\td[d]?bc') { return $false }
    if ($f -match '\\lib\\gettext\\') { return $false }
    if ($f -match '\\lib\\term') { return $false }
    if ($f -match '\\lib\\pkgconfig\\') { return $false }
    if ($f -match '\\lib\\libear\\') { return $false }
    if ($f -match '\\include\\(ddk|wrl|GL|KHR|sdks|psdk_inc|sec_api|mssip|lmaccess|lm[a-z]+|wincrypt|winresrc)') { return $false }
    if ($f -match '\\include\\(mshtml|msxml|sapi|d3d12|uiautomation|windows\.ui|shobjidl)') { return $false }
    if ($f -match '\\include\\c\+\+\\v1\\..*\.(mod|txt)$') { return $false }
    if ($f -match '\\bin\\(clang-tidy|clangd|clang-format|clang-check|clang-repl|clang-scan-deps|clangd-indexer|clang-sycl-linker|clang-nvlink-wrapper|clang-offload-bundler|clang-offload-packager|clang-refactor|diagtool|hmaptool|c-index-test|cpp\.exe|c\+\+\.exe|cc\.exe|clang-cpp\.exe|clang-extdef-mapping|clang-installapi|clang-linker-wrapper|clang-tblgen|amdgpu-arch|nvptx-arch|offload-arch|git-clang-format|ld64\.lld|lld-link|wasm-ld|lld)(\.exe)?$') { return $false }
    return $true
}
Copy-FilesInto $clangFiles '/clang64/' (Join-Path $StageDir 'toolchain\clang64') $clangFilter

# ---- ucrt64 ----------------------------------------------------------------
Write-Step 'Collecting ucrt64 files'
$ucrtFiles = Get-PackageFiles $ucrtPackages '/ucrt64/'
Write-Host ("  {0} files in packages" -f $ucrtFiles.Count)

$ucrtFilter = {
    param($f)
    $name = Split-Path -Leaf $f
    if ($name -match '\.(pdb|lib|exp|la|m4|pc|cmake|hpp|py)$') { return $false }
    if ($f -match '\\lib\\cmake\\') { return $false }
    if ($f -match '\\include\\(ddk|wrl|GL|KHR|sdks|psdk_inc|sec_api)') { return $false }
    if ($f -match '\\include\\c\+\\+\\') { return $false }
    if ($f -match '\\bin\\(gdb|gdbserver|gfortran\.exe\.debug|gcc-ar|gcc-nm|gcc-ranlib|gcc-[0-9]+|c\+\+|g\+\+|cpp|gcc-.*|lto-dump|gcov|objdump|nm|objcopy|readelf|randlib|strip|strings|addr2line|dlltool|dllwrap|size)(\.exe)?$') { return $false }
    # Versioned driver aliases (x86_64-w64-mingw32-*.exe) are wrappers around the
    # same compiler; CMake and the SDK only call gfortran by name.
    if ($f -match '\\bin\\x86_64-w64-mingw32-[^\\]*\.exe$') { return $false }
    # cc1plus and lto1 are unused: C/C++ compilation is done by clang. cc1 stays
    # because windres runs gcc as its preprocessor for the manifest resource.
    if ($f -match '\\gcc\\.*\\(cc1plus|lto1|g\+\+-mapper-server|collect2|install-tools)') { return $false }
    if ($f -match '\\lib\\(libstdc\+\+|libisl|libcrypto|libssl|libsystre|libtre|libffi|libiconv|libintl|libasprintf|libcharset|libbz2|libexpat|liblzma|libzstd|libz\.a)') { return $false }
    if ($f -match '\\lib\\lib[^\\]+_apiset\.a$') { return $false }
    return $true
}
Copy-FilesInto $ucrtFiles '/ucrt64/' (Join-Path $StageDir 'toolchain\ucrt64') $ucrtFilter

# The gfortran driver looks for the assembler on COMPILER_PATH, which resolves
# relative to gfortran.exe: <dir>/..\lib\...\ucrt64\bin holds as.exe/ld.exe.

# ---- tools: CMake + Ninja --------------------------------------------------
Write-Step 'Staging CMake and Ninja'
$toolsDir = Join-Path $StageDir 'toolchain\tools'
$cmakeStage = Join-Path $toolsDir 'cmake'

# Locate CMake: the CMake on PATH first (the CI runner's tool cache and a local
# install both put it there), then the conventional install location.
$cmakeExe = (Get-Command cmake -ErrorAction SilentlyContinue).Source
if (-not $cmakeExe) {
    $candidate = 'C:\Program Files\CMake\bin\cmake.exe'
    if (Test-Path -LiteralPath $candidate) { $cmakeExe = $candidate }
}
if (-not $cmakeExe) { throw 'CMake not found on PATH or in C:\Program Files\CMake\bin.' }
$cmakeSrc = Split-Path -Parent (Split-Path -Parent $cmakeExe)
New-Item -ItemType Directory -Force -Path (Join-Path $cmakeStage 'bin') | Out-Null
Copy-Item -LiteralPath $cmakeExe -Destination (Join-Path $cmakeStage 'bin\cmake.exe') -Force
$cmakeShare = Get-ChildItem -Path (Join-Path $cmakeSrc 'share') -Directory | Where-Object { $_.Name -like 'cmake-*' } | Select-Object -First 1
if (-not $cmakeShare) { throw "CMake share/cmake-* directory not found under $cmakeSrc." }
New-Item -ItemType Directory -Force -Path (Join-Path $cmakeStage 'share') | Out-Null
Copy-Item -Path $cmakeShare.FullName -Destination (Join-Path $cmakeStage ('share\' + $cmakeShare.Name)) -Recurse -Force

$ninjaExe = (Get-Command ninja -ErrorAction SilentlyContinue).Source
if (-not $ninjaExe -and (Test-Path -LiteralPath 'C:\bin\ninja.exe')) { $ninjaExe = 'C:\bin\ninja.exe' }
if (-not $ninjaExe) { throw 'ninja.exe not found on PATH or at C:\bin\ninja.exe.' }
New-Item -ItemType Directory -Force -Path $toolsDir | Out-Null
Copy-Item -LiteralPath $ninjaExe -Destination (Join-Path $toolsDir 'ninja.exe') -Force

# ---- helper files ----------------------------------------------------------
Write-Step 'Staging helper files'
Copy-Item -LiteralPath (Join-Path $PSScriptRoot '..\installer\kwxenv.cmd') -Destination (Join-Path $StageDir 'kwxenv.cmd') -Force
Copy-Item -LiteralPath (Join-Path $PSScriptRoot '..\LICENSE') -Destination (Join-Path $StageDir 'LICENSE') -Force
Get-Content -LiteralPath (Join-Path $StageDir 'sdk\VERSION.txt') -ErrorAction SilentlyContinue | ForEach-Object { $_ } | Set-Content -LiteralPath (Join-Path $StageDir 'version.txt') -Encoding utf8

$readme = @'
kwxFortran SDK is installed.

Start a project:
  1. Open a new terminal (the installer added <install>\bin to PATH) or run:
       <install>\kwxenv.cmd
  2. Create and build a project:
       kwxnew hello
  3. Edit hello\src\main.f90, then rebuild:
       cmake --build hello\build

The executable is written to hello\build\bin\hello.exe.

Documentation: <install>\sdk\docs\sdk.md
'@
Set-Content -LiteralPath (Join-Path $StageDir 'README-after-install.txt') -Value $readme -Encoding utf8

Write-Step 'Payload summary'
$total = (Get-ChildItem -LiteralPath $StageDir -Recurse -File | Measure-Object -Property Length -Sum).Sum
Write-Host ("  {0} total, {1:N1} MB" -f $StageDir, ($total / 1MB))
