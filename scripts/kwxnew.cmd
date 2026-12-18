@echo off
setlocal EnableExtensions

rem kwxnew - create and build a new kwxFortran GUI project from the SDK template.
rem
rem   kwxnew <name> [<directory>]
rem
rem <name>      project name (must be a valid Fortran identifier start: letter or
rem             underscore; '-' and spaces become '_')
rem <directory> where to create the project; defaults to <name> in the current
rem             directory
rem
rem The script expects kwxFortran.cmd/setup to be installed, or KWXFORTRAN_SDK
rem to point at the extracted SDK root (the directory holding template/ and
rem lib/cmake/kwxFortran/kwxFortranConfig.cmake).

if "%~1"=="" goto :usage
if /I "%~1"=="help" goto :usage
if /I "%~1"=="-h" goto :usage
if /I "%~1"=="/?" goto :usage

set "APP_NAME=%~1"
set "DEST=%~2"
if "%DEST%"=="" set "DEST=%CD%\%APP_NAME%"

rem Locate the SDK: KWXFORTRAN_SDK wins; otherwise the parent of this script's
rem bin directory (an extracted SDK), or <parent>\sdk (an installed SDK whose
rem launchers live in <install>\bin).
set "SDK="
if defined KWXFORTRAN_SDK set "SDK=%KWXFORTRAN_SDK%"
if not defined SDK for %%I in ("%~dp0..") do if exist "%%~fI\template\CMakeLists.txt" set "SDK=%%~fI"
if not defined SDK for %%I in ("%~dp0..") do if exist "%%~fI\sdk\template\CMakeLists.txt" set "SDK=%%~fI\sdk"
if not defined SDK for %%I in ("%~dp0..") do set "SDK=%%~fI"

if not exist "%SDK%\template\CMakeLists.txt" (
    echo ERROR: kwxFortran SDK not found at "%SDK%".
    echo Run this from the installed SDK's bin directory, or set KWXFORTRAN_SDK to the SDK root.
    exit /b 1
)

rem An installed SDK carries a pinned toolchain next to sdk\: make it usable
rem without the user first opening kwxenv.cmd.
for %%I in ("%SDK%\..") do set "INSTALL_ROOT=%%~fI"
if exist "%INSTALL_ROOT%\toolchain\ucrt64\bin\gfortran.exe" (
    set "PATH=%INSTALL_ROOT%\toolchain\clang64\bin;%INSTALL_ROOT%\toolchain\ucrt64\bin;%INSTALL_ROOT%\toolchain\tools\cmake\bin;%INSTALL_ROOT%\toolchain\tools;%PATH%"
)

where cmake >nul 2>&1
if errorlevel 1 (
    echo ERROR: cmake not found on PATH. Install CMake 3.30+ or use the kwxFortran installer.
    exit /b 1
)
where ninja >nul 2>&1
if errorlevel 1 (
    echo ERROR: ninja not found on PATH. Install Ninja or use the kwxFortran installer.
    exit /b 1
)
where gfortran >nul 2>&1
if errorlevel 1 (
    echo ERROR: gfortran not found on PATH. Use the kwxFortran installer or add the
    echo        toolchain's ucrt64\bin directory to PATH.
    exit /b 1
)
where clang++ >nul 2>&1
if errorlevel 1 (
    echo ERROR: clang++ not found on PATH. Use the kwxFortran installer or add the
    echo        toolchain's clang64\bin directory to PATH.
    exit /b 1
)

if exist "%DEST%\CMakeLists.txt" (
    echo ERROR: "%DEST%" already contains a project. Choose another directory.
    exit /b 1
)

if not exist "%DEST%" mkdir "%DEST%"
if errorlevel 1 (
    echo ERROR: cannot create "%DEST%".
    exit /b 1
)

echo Copying template to "%DEST%"...
cmake -E copy_directory "%SDK%\template" "%DEST%"
if errorlevel 1 (
    echo ERROR: failed to copy the template.
    exit /b 1
)

rem Substitute @APP_NAME@ and sanitize the Fortran identifier (e.g. "my-app" -> "my_app").
rem kwxnew.cmake writes the final identifier to a temp file; the launcher uses
rem it only for the completion message, so the artifact name always matches.
set "IDENT_FILE=%TEMP%\kwxnew-%RANDOM%%RANDOM%.ident"
cmake -DAPP_NAME="%APP_NAME%" -DPROJECT_DIR="%DEST%" -DIDENT_OUT="%IDENT_FILE%" -P "%SDK%\bin\kwxnew.cmake"
if errorlevel 1 (
    echo ERROR: failed to initialize the template.
    exit /b 1
)
set "APP_IDENT=%APP_NAME%"
if exist "%IDENT_FILE%" (
    set /p APP_IDENT=<"%IDENT_FILE%"
    del "%IDENT_FILE%" >nul 2>&1
)

echo Configuring "%DEST%"...
cmake -S "%DEST%" -B "%DEST%\build" -G Ninja ^
    -DCMAKE_BUILD_TYPE=Release ^
    "-DCMAKE_PREFIX_PATH=%SDK%" ^
    "-DCMAKE_TOOLCHAIN_FILE=%SDK%\cmake\gfortran-toolchain.cmake"
if errorlevel 1 (
    echo ERROR: cmake configure failed.
    exit /b 1
)

echo Building "%DEST%"...
cmake --build "%DEST%\build"
if errorlevel 1 (
    echo ERROR: build failed.
    exit /b 1
)

echo.
echo Built "%DEST%\build\bin\%APP_IDENT%.exe"
echo Edit "%DEST%\src\main.f90", then rebuild with: cmake --build "%DEST%\build"
exit /b 0

:usage
echo Usage: kwxnew ^<name^> [^<directory^>]
echo.
echo   Creates a new kwxFortran project from the SDK template and builds it.
echo.
echo   kwxnew hello             create and build .\hello
echo   kwxnew hello D:\src\app  create and build D:\src\app
exit /b 0
