# kwxFortran SDK

The SDK is a relocatable development kit: the compiled kwxFortran library, its
precompiled Fortran module interface files (`.mod`), the wxWidgets static
archives and headers, the Win32 manifest resource, the static Fortran/C++
runtime archives, a starter project and the `kwxnew` launcher. A user project
consumes it with a single `find_package(kwxFortran REQUIRED)`.

## Getting an SDK

Two ways, both from the `Publish SDK` workflow (`.github/workflows/publish-sdk.yml`):

| Artifact | What it is | Use |
| --- | --- | --- |
| `kwxfortran-win-clang-Release.tar.xz` | The SDK bundle | Extract anywhere, point CMake at it |
| `kwxFortran-SDK-<version>-setup.exe` | Installer: the SDK **plus** a pinned gfortran 15.2 / clang 21 / CMake / Ninja toolchain and `kwxnew` | Install, open a terminal, run `kwxnew hello` |

Both are attached to the rolling prerelease `kwxfortran-win-clang-latest`:

```
https://github.com/KeyWorksRW/kwxFortran/releases/download/kwxfortran-win-clang-latest/kwxfortran-win-clang-Release.tar.xz
```

## SDK layout

```
lib/libkwxFortran.a           the library (kwxFortran.lib on the MSVC ABI)
lib/libkwxFFI.a               the C FFI it calls (kwxFFI.lib)
lib/cmake/kwxFortran/         the CMake package config (find_package(kwxFortran))
modules/*.mod                 precompiled Fortran modules (kwxffi, wx_*, kwx_types_*)
wx/lib/<variant>/*.a          wxWidgets static archives + mswu/wx/setup.h
wx/include/wx/...             wxWidgets public headers
rc/kwxFortran.rc + .manifest  Win32 manifest (Common Controls v6, PerMonitorV2 DPI)
runtime/*.a                   static libgfortran/libquadmath/libgcc/libc++ (GNU ABI)
cmake/gfortran-toolchain.cmake  gfortran + clang toolchain file
bin/kwxnew.cmd + kwxnew.cmake  create and build a starter project
template/                     the starter project (CMakeLists, presets, src/main.f90)
docs/sdk.md                   this document
```

## Using the SDK bundle

Extract the archive anywhere and configure a project against it.

```cmake
cmake_minimum_required(VERSION 3.30)
project(myapp LANGUAGES Fortran CXX C)
if(WIN32)
    enable_language(RC)
endif()
set(CMAKE_CXX_STANDARD 23)
find_package(kwxFortran REQUIRED)
add_executable(myapp src/main.f90 $<$<BOOL:${WIN32}>:${KWXFORTRAN_RC_FILE}>)
target_link_libraries(myapp PRIVATE kwxFortran::kwxFortran)
set_target_properties(myapp PROPERTIES LINKER_LANGUAGE CXX)
```

```sh
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_PREFIX_PATH=C:/path/to/kwxFortran-sdk \
      -DCMAKE_TOOLCHAIN_FILE=C:/path/to/kwxFortran-sdk/cmake/gfortran-toolchain.cmake
cmake --build build
```

`kwxFortran::kwxFortran` carries everything the link needs: the Fortran module
directory, `-ffree-line-length-none` (FFI lines exceed 132 columns), `-mwindows`,
`--start-group` around the cyclic archives, every wxWidgets archive and the
Win32 system libraries. `find_package` checks the consumer's compilers against
the SDK's: the `.mod` files are compiler-generated, so gfortran must match the
major version the SDK was built with and the C++ compiler family must match.

Set `KWXFORTRAN_STATIC_RUNTIME=OFF` before `find_package` to link the consumer's
own runtimes instead of the bundled static archives.

### Package variables

| Variable | Meaning |
| --- | --- |
| `KWXFORTRAN_VERSION` | SDK version |
| `KWXFORTRAN_MODULES_DIR` | precompiled `.mod` directory |
| `KWXFORTRAN_WX_LIB_DIR` | wxWidgets archive directory |
| `KWXFORTRAN_RUNTIME_DIR` | bundled static runtime directory |
| `KWXFORTRAN_RC_FILE` | Win32 manifest resource |
| `KWXFORTRAN_TOOLCHAIN_FILE` | the `gfortran-toolchain.cmake` shipped in the SDK |
| `KWXFORTRAN_INCLUDE_DIRS` | include/module directories |
| `KWXFORTRAN_LIBRARIES` | `kwxFortran::kwxFortran` |

## Using `kwxnew`

```
kwxnew <name> [<directory>]
```

Copies `template/` to `<directory>` (default `.\<name>`), substitutes the project
name, configures with Ninja and builds. The executable lands in
`<directory>\build\bin\<name>.exe`. Edit `src\main.f90`, then rebuild with
`cmake --build <directory>\build`.

`kwxnew` expects `KWXFORTRAN_SDK` to point at the SDK root, or to be run from an
installed SDK (where it finds the sibling `sdk\` directory).

## SDK root variables inside a build tree

The root `CMakeLists.txt` writes install rules for the SDK. After a Release
build:

```sh
cmake --install build-release --prefix C:/path/to/kwxFortran-sdk
```

`cmake --install` writes the layout above. The version file
`lib/cmake/kwxFortran/kwxFortranConfigVersion.cmake` lets `find_package` enforce a
compatible version.

## The installer

`installer/kwxFortran.iss` (Inno Setup 6) turns the SDK plus a pruned toolchain
into a one-click installer:

```
<install>\bin\kwxnew.cmd             on PATH after install
<install>\kwxenv.cmd                 opens a command prompt with the toolchain on PATH
<install>\sdk\                       the SDK
<install>\toolchain\clang64\         clang/clang++ (LLVM-MinGW, libc++)
<install>\toolchain\ucrt64\          gfortran, windres
<install>\toolchain\tools\           cmake.exe, ninja.exe
```

`scripts/stage-installer-payload.ps1` builds the payload from an MSYS2 install:
it reads `pacman -Ql` for the packages that supplied the precompiled `.mod` files
and copies a pruned tree (compiler drivers, runtime archives, headers, linker,
clang resource directory; LLVM/clang static archives and dev-only tools are
excluded). The workflow then smoke-tests the staged toolchain with only its own
directories on `PATH` before building the installer.

Build the installer locally after staging:

```powershell
pwsh -File scripts/stage-installer-payload.ps1 -SdkDir <sdk> -StageDir <payload>
iscc /DStageDir=<payload> /DOutputDir=dist /DAppVersion=0.1.0 installer\kwxFortran.iss
```

The installer writes `KWXFORTRAN_SDK` and appends `<install>\bin` to `PATH`
(HKCU for a per-user install, HKLM for a machine-wide one).

## Notes and limits

- Windows x64 only for now. The SDK's `find_package` and the installer are built
  around the `win-clang` lane (`gfortran` + `clang++`).
- `wxWidgets` is bundled as static archives built with `wxUSE_UNICODE_UTF8=1`;
  the SDK's headers and `mswu/wx/setup.h` are the ones those archives expect.
- The generated `.mod` files are compiler-version locked. An SDK built by gfortran
  15.2 rejects a consumer using gfortran 14 or 16 with a `FATAL_ERROR` naming both
  versions; rebuild the SDK with the consumer's gfortran major version.
- `kwxnew` builds with `-DCMAKE_BUILD_TYPE=Release`; use the generated
  `build-debug` preset (or `-DCMAKE_BUILD_TYPE=Debug`) for debugging.
