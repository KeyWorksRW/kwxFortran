@echo off
setlocal

rem Build the kwxFortran quick test app. This is a build-only path: nothing is
rem launched and no window is created.
rem
rem   build_quick.cmd        build tests\quick (the verification gate)
rem   build_quick.cmd help   this text
rem
rem tests\quick is a standalone CMake project (see tests\quick\CMakeLists.txt).
rem It is configured once with its own single-config preset:
rem   cmake --fresh --preset ninja-gfortran-debug   (from tests/quick)
rem which writes the tree this script builds: tests\quick\build-debug.
rem
rem The target is `quick`; CMakeLists.txt sets OUTPUT_NAME quick_main, so the
rem artifact is bin\Debug\quick_main.exe -- the binary tests\drive_quick.ps1
rem and the "Quick" task launch.

cd /D "%~dp0"

if /I "%~1"=="help" goto :usage
if /I "%~1"=="-h" goto :usage
if /I "%~1"=="/?" goto :usage

if not exist "tests\quick\build-debug\build.ninja" goto :configure

goto :build

:configure
rem The tree is missing or was never configured: configure it with its own
rem preset (Debug is the verification configuration).
where cmake >nul 2>&1
if errorlevel 1 goto :no_cmake
pushd tests\quick
cmake --fresh --preset ninja-gfortran-debug
if errorlevel 1 (
    popd
    echo ERROR: cmake configure of tests\quick failed.
    exit /b 1
)
popd

:build
where cmake >nul 2>&1
if errorlevel 1 goto :no_cmake

cmake --build tests\quick\build-debug --target quick
if errorlevel 1 (
    echo ERROR: build of tests\quick\build-debug --target quick failed.
    exit /b 1
)

exit /b 0

:usage
echo Usage: build_quick.cmd
echo.
echo   build_quick.cmd        build tests\quick and exit with the build status
echo   build_quick.cmd help   this text
exit /b 0

:no_cmake
echo ERROR: cmake not found on PATH.
exit /b 1
