@echo off
rem kwxenv - put the installed kwxFortran toolchain on PATH for this console.
rem
rem   kwxenv                  start a command prompt with the toolchain ready
rem   kwxenv <command> ...    run a command with the toolchain ready
rem
rem The installer copies this file and kwxFortran.cmd to <install>\. The
rem toolchain layout is:
rem   toolchain\clang64\bin   clang/clang++, libc++
rem   toolchain\ucrt64\bin    gfortran, windres
rem   toolchain\tools         cmake.exe, ninja.exe

setlocal EnableExtensions

for %%I in ("%~dp0.") do set "SDK_ROOT=%%~fI"
set "TOOLCHAIN=%SDK_ROOT%\toolchain"
set "CLANG64=%TOOLCHAIN%\clang64\bin"
set "UCRT64=%TOOLCHAIN%\ucrt64\bin"
set "TOOLS=%TOOLCHAIN%\tools"
set "CMAKETOOLS=%TOOLS%\cmake\bin"

if not exist "%CLANG64%\clang++.exe" (
    echo ERROR: "%CLANG64%\clang++.exe" not found. Reinstall kwxFortran SDK.
    exit /b 1
)
if not exist "%UCRT64%\gfortran.exe" (
    echo ERROR: "%UCRT64%\gfortran.exe" not found. Reinstall kwxFortran SDK.
    exit /b 1
)

rem gfortran first: cmake/gfortran-toolchain.cmake prepends gfortran's own
rem directory and clears LIBRARY_PATH/CPLUS_INCLUDE_PATH, but tools that do not
rem read it still expect the compiler drivers and the LLVM DLLs to be reachable.
set "PATH=%CLANG64%;%UCRT64%;%CMAKETOOLS%;%TOOLS%;%PATH%"
set "KWXFORTRAN_SDK=%SDK_ROOT%\sdk"

if "%~1"=="" (
    echo kwxFortran SDK %SDK_ROOT%
    echo Use "kwxnew ^<name^>" to create and build a project, then edit src\main.f90.
    goto :shell
)

if "%~1"=="kwxnew" (
    "%SDK_ROOT%\bin\kwxnew.cmd" %2 %3
    exit /b %ERRORLEVEL%
)

%*
exit /b %ERRORLEVEL%

:shell
cmd.exe /K
exit /b 0
