# CMake 3.30 required for FetchContent performance improvements (CMP0168)
cmake_minimum_required(VERSION 3.30)

string(TIMESTAMP YEAR "%y") # e.g., "25"
string(TIMESTAMP DOY "%j") # e.g., "192"
string(TIMESTAMP PROJECT_YEAR "%Y")
math(EXPR BUILD_NUM "${YEAR}%100 * 1000 + ${DOY}")

set(PROJECT_VERSION_MAJOR 0)
set(PROJECT_VERSION_MINOR 1)
set(PROJECT_VERSION_PATCH 0)
set(PROJECT_VERSION_BUILD ${BUILD_NUM})
set(PROJECT_VERSION_YEAR ${PROJECT_YEAR})

project(kwxFortran
    LANGUAGES CXX C Fortran
    VERSION ${PROJECT_VERSION_MAJOR}.${PROJECT_VERSION_MINOR}.${PROJECT_VERSION_PATCH}.${PROJECT_VERSION_BUILD}
    DESCRIPTION "kwxFortran - Fortran bindings for wxWidgets via kwxFFI"
    HOMEPAGE_URL "https://github.com/KeyWorksRW/kwxFortran")

# ###################### General Settings #######################
set(CMAKE_CXX_STANDARD 23)
set(CMAKE_CXX_STANDARD_REQUIRED True)
set(CMAKE_CXX_EXTENSIONS OFF)

# Global default: all Fortran targets write .mod files here (per-target property
# Fortran_MODULE_DIRECTORY on kwxFortran also sets this, but setting it globally
# ensures example executables and any future targets never fall back to src/).
#
# Fortran invalidates every object that USEs a module when that module's .mod
# changes, with no per-symbol granularity, so the .mod layout decides how much a
# kwxFFI change costs: kwxgen emits the raw interfaces as one module per wx area
# (kwxffi_core, kwxffi_window, kwxffi_controls, ...) and the handle types as one
# module per area (kwx_types_core, kwx_types_window, ...), and each generated
# class module USEs only the areas it calls. The umbrella modules kwxffi and
# kwx_types (wx/kwxffi_gen.f90, wx/kwx_types.f90) re-export every area and are
# meant for sample/example code, never for the generated bindings.
# Fortran_MODULE_DIRECTORY does not support $<CONFIG> (CMake would emit the
# generator expression literally), so Debug and Release in one multi-config tree
# would share a single modules/ directory and silently invalidate each other.
# Therefore each configuration gets its own single-config Ninja tree
# (build-debug/, build-release/) with its own modules/ directory. See
# CMakePresets.json.
set(CMAKE_Fortran_MODULE_DIRECTORY "${CMAKE_BINARY_DIR}/modules")

# Default to Release build if not specified
if(NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE Release CACHE STRING "Build type" FORCE)
endif()

# ###################### Compiler ABI Detection #######################
# On Windows, ifx uses MSVC ABI (cl/clang-cl) while gfortran uses GNU ABI (g++/clang++).
# Detect which ABI is in use to set correct output dirs and wxWidgets include paths.
# On Linux/macOS, both compilers use GNU ABI — no branching needed.
if(WIN32)
    if(MSVC OR CMAKE_CXX_SIMULATE_ID STREQUAL "MSVC")
        set(KWXF_MSVC_ABI TRUE)
        set(KWXF_BIN_DIR "${PROJECT_SOURCE_DIR}/bin-ifx")
        set(KWXF_LIB_DIR "${PROJECT_SOURCE_DIR}/lib-ifx")
        message(STATUS "Compiler ABI: MSVC (ifx + cl/clang-cl)")
    else()
        set(KWXF_MSVC_ABI FALSE)
        set(KWXF_BIN_DIR "${PROJECT_SOURCE_DIR}/bin")
        set(KWXF_LIB_DIR "${PROJECT_SOURCE_DIR}/lib")
        message(STATUS "Compiler ABI: GNU (gfortran + clang/clang++)")
    endif()
else()
    set(KWXF_BIN_DIR "${PROJECT_SOURCE_DIR}/bin")
    set(KWXF_LIB_DIR "${PROJECT_SOURCE_DIR}/lib")
endif()

# Validate compiler pairing on Windows
if(WIN32)
    if(CMAKE_Fortran_COMPILER_ID STREQUAL "Intel" AND NOT KWXF_MSVC_ABI)
        message(FATAL_ERROR
            "ifx on Windows requires cl.exe or clang-cl as the C++ compiler.\n"
            "Use the ninja-ifx-debug / ninja-ifx-release preset, or"
            "ninja-ifx-clangcl-debug / ninja-ifx-clangcl-release.")
    elseif(CMAKE_Fortran_COMPILER_ID STREQUAL "GNU" AND KWXF_MSVC_ABI)
        message(FATAL_ERROR
            "gfortran on Windows requires g++ or clang++ (GNU mode, not clang-cl).\n"
            "Use the ninja-gfortran-debug or ninja-gfortran-release preset.")
    endif()
endif()

# ###################### DWARF version #######################
# GCC 15 defaults to DWARF-5, which stores line-table file/directory names in a
# separate .debug_line_str section.  LLDB on Windows (PE/COFF) may not read that
# section, causing breakpoints in Fortran (and gcc-compiled C++) to silently fail.
# Force DWARF-4 for all non-MSVC compilers so that file names stay inline in
# .debug_line — universally supported by every LLDB version.
if(NOT KWXF_MSVC_ABI)
    add_compile_options(
        $<$<AND:$<COMPILE_LANGUAGE:C,CXX,Fortran>,$<CONFIG:Debug,RelWithDebInfo>>:-gdwarf-4>
    )
endif()

# ###################### sccache #######################
find_program(SCCACHE_PROGRAM sccache)
if(SCCACHE_PROGRAM)
    message(STATUS "sccache found: ${SCCACHE_PROGRAM}")
    set(CMAKE_C_COMPILER_LAUNCHER "${SCCACHE_PROGRAM}")
    set(CMAKE_CXX_COMPILER_LAUNCHER "${SCCACHE_PROGRAM}")

    # sccache cannot cache MSVC's /Zi (separate PDB files). Use /Z7 (embedded)
    # instead for Debug and RelWithDebInfo configs. CMake 3.25+ (CMP0141 NEW)
    # honours CMAKE_MSVC_DEBUG_INFORMATION_FORMAT; this is a no-op on non-MSVC.
    if(MSVC)
        set(CMAKE_MSVC_DEBUG_INFORMATION_FORMAT
            "$<$<CONFIG:Debug,RelWithDebInfo>:Embedded>")
    endif()
else()
    message(STATUS "sccache not found; building without a compiler cache")
endif()

# ###################### Options #######################

# Use the published prebuilt kwxFFI + wxWidgets bundle instead of fetching and
# compiling them from source. Set to OFF to build from source, or to the path
# of an already-extracted bundle to skip the download. No bundle is published
# for macOS or Linux, so the default is ON only on Windows.
if(WIN32)
    option(KWXFFI_USE_PREBUILT "Use the prebuilt kwxFFI + wxWidgets bundle" ON)
else()
    option(KWXFFI_USE_PREBUILT "Use the prebuilt kwxFFI + wxWidgets bundle" OFF)
endif()

include(FetchContent)

# Suppress verbose FetchContent git output (CMake 3.30+)
set(FETCHCONTENT_QUIET ON)

#-----------------------------------------------------------------------------
# Download the prebuilt bundle for this toolchain lane when KWXFFI_USE_PREBUILT
# is the boolean ON (the default on Windows) rather than a path to an extracted
# bundle. ifx + cl/clang-cl (MSVC ABI) uses the win-msvc lane, matching the
# KWXF_MSVC_ABI split above; gfortran + clang uses the win-clang lane.
#-----------------------------------------------------------------------------
if(KWXFFI_USE_PREBUILT MATCHES "^([Oo][Nn]|[Tt][Rr][Uu][Ee]|[Yy][Ee][Ss]|1)$")
    if(MSVC OR CMAKE_CXX_SIMULATE_ID STREQUAL "MSVC")
        set(kwxffi_prebuilt_lane win-msvc)
    else()
        set(kwxffi_prebuilt_lane win-clang)
    endif()
    message(STATUS "Downloading prebuilt kwxFFI bundle (${kwxffi_prebuilt_lane}) ...")
    FetchContent_Declare(kwxffi_prebuilt
        URL https://github.com/KeyWorksRW/kwxFFI/releases/download/kwxffi-${kwxffi_prebuilt_lane}-latest/kwxffi-${kwxffi_prebuilt_lane}-Release.tar.xz
        DOWNLOAD_NO_PROGRESS TRUE
    )
    FetchContent_MakeAvailable(kwxffi_prebuilt)
    set(KWXFFI_USE_PREBUILT "${kwxffi_prebuilt_SOURCE_DIR}" CACHE PATH
        "Extracted prebuilt kwxFFI + wxWidgets tree" FORCE)
endif()

message(STATUS "Fetching kwxFFI and wxWidgets (this may take awhile) ...")

FetchContent_Declare(
    kwxFFI
    GIT_REPOSITORY https://github.com/KeyWorksRW/kwxFFI.git
    GIT_TAG origin/main
    GIT_SHALLOW TRUE
    UPDATE_DISCONNECTED FALSE  # Explicitly enable updates
)

message(NOTICE "Configuring kwxFFI...")

# kwxFFI is always built as a static library (never a DLL) so that wxWidgets
# exists in exactly one copy inside the final executable. Force both options
# before kwxFFI's CMakeLists defines its targets, overriding any cached value.
set(KWXFFI_BUILD_SHARED OFF CACHE BOOL "Build kwxFFI as shared library" FORCE)
set(KWXFFI_BUILD_BOTH OFF CACHE BOOL "Build both static and shared kwxFFI" FORCE)

FetchContent_MakeAvailable(kwxFFI)

if(KWXFFI_BUILD_SHARED OR KWXFFI_BUILD_BOTH)
    message(FATAL_ERROR
        "kwxFortran requires a static kwxFFI. Shared (DLL) builds are not supported "
        "because the kwxApp_* bridge lives inside kwxFFI and wxWidgets must resolve to a "
        "single copy per process.")
endif()

# Override kwxFFI output directories to place the static library in root bin/ directory.
# Imported targets (prebuilt mode) have no build outputs, so the override is source-only.
if(NOT KWXFFI_USE_PREBUILT)
    set_target_properties(kwxFFI PROPERTIES
        ARCHIVE_OUTPUT_DIRECTORY "${KWXF_BIN_DIR}/$<CONFIG>"
        LIBRARY_OUTPUT_DIRECTORY "${KWXF_BIN_DIR}/$<CONFIG>"
        RUNTIME_OUTPUT_DIRECTORY "${KWXF_BIN_DIR}/$<CONFIG>"
    )
endif()

message(NOTICE "kwxFFI has been fetched and configured.")
message(STATUS "kwxFFI sources: " ${kwxFFI_SOURCE_DIR})

# Define wxWidgets paths (kwxFFI fetches wxWidgets as a subdependency)
# These match the FetchContent directory structure
if(KWXFFI_USE_PREBUILT)
    set(WX_SRC_DIR ${wxWidgets_SOURCE_DIR})
    set(WX_BUILD_DIR ${wxWidgets_BUILD_DIR})
else()
    set(WX_SRC_DIR ${CMAKE_BINARY_DIR}/_deps/wxwidgets-src)
    set(WX_BUILD_DIR ${CMAKE_BINARY_DIR}/_deps/wxwidgets-build)
    if(WIN32)
        set(WX_LIB_DIR "${WX_BUILD_DIR}/lib/vc_x64_lib")
    endif()
endif()
message(STATUS "wxWidgets sources: " ${WX_SRC_DIR})
message(STATUS "wxWidgets build: " ${WX_BUILD_DIR})

# Directory holding the wxWidgets static archives and the generated setup.h
# (mswu/). A prebuilt kwxFFI bundle exposes it through WX_LIB_DIR (derived from
# the wxbase archive by kwx-prebuilt.cmake); a source build places the archives
# in lib/<toolset>_x64_lib.
if(WIN32)
    if(KWXFFI_USE_PREBUILT AND DEFINED WX_LIB_DIR AND EXISTS "${WX_LIB_DIR}/mswu")
        set(KWXF_WX_LIB_DIR "${WX_LIB_DIR}")
    else()
        file(GLOB _kwxf_wx_lib_dirs "${WX_BUILD_DIR}/lib/*_x64_lib")
        list(LENGTH _kwxf_wx_lib_dirs _kwxf_wx_lib_count)
        if(_kwxf_wx_lib_count GREATER 0)
            list(GET _kwxf_wx_lib_dirs 0 KWXF_WX_LIB_DIR)
        endif()
        unset(_kwxf_wx_lib_dirs)
        unset(_kwxf_wx_lib_count)
    endif()
else()
    set(KWXF_WX_LIB_DIR "${WX_BUILD_DIR}/lib")
endif()

# ###################### Fortran Library Target #######################

include(file_list.cmake)

add_library(kwxFortran STATIC ${CXX_SOURCES} ${FORTRAN_SOURCES})

# Generated bindings must exist before compiling Fortran sources
if(TARGET generate_fortran_bindings)
    add_dependencies(kwxFortran generate_fortran_bindings)
endif()

# Link against kwxFFI for the FFI symbols and the kwxApp_* bridge, and against wxWidgets
# because that bridge calls into wx, so wx must be present at final link. Both kwxFFI and
# wxWidgets are static libraries.
target_link_libraries(kwxFortran PRIVATE kwxFFI wxbase wxcore)

# Include wxWidgets headers for the kwxApp_* bridge reached through kwxFFI (platform-specific
# setup.h location)
target_include_directories(kwxFortran PRIVATE
    ${WX_SRC_DIR}/include
)

if(WIN32)
    if(KWXFFI_USE_PREBUILT)
        target_include_directories(kwxFortran PRIVATE
            ${WX_LIB_DIR}/mswu
        )
    elseif(KWXF_MSVC_ABI)
        target_include_directories(kwxFortran PRIVATE
            ${WX_BUILD_DIR}/lib/vc_x64_lib/mswu
        )
    else()
        # wxWidgets names this directory based on the C++ compiler:
        # clang_x64_lib (clang++), gcc_x64_lib (g++), etc.
        file(GLOB _wx_lib_dirs "${WX_BUILD_DIR}/lib/*_x64_lib")
        list(GET _wx_lib_dirs 0 _wx_lib_dir)
        target_include_directories(kwxFortran PRIVATE
            ${_wx_lib_dir}/mswu
        )
        unset(_wx_lib_dirs)
        unset(_wx_lib_dir)
    endif()
elseif(APPLE)
    target_include_directories(kwxFortran PRIVATE
        ${WX_BUILD_DIR}/lib/osx_cocoa-unicode-static
    )
elseif(UNIX)
    target_include_directories(kwxFortran PRIVATE
        ${WX_BUILD_DIR}/lib/gtk3_unixu-3.3/include
    )
endif()

set_target_properties(kwxFortran PROPERTIES
    Fortran_MODULE_DIRECTORY ${CMAKE_BINARY_DIR}/modules
    ARCHIVE_OUTPUT_DIRECTORY ${KWXF_LIB_DIR}/$<CONFIG>
)

# Make Fortran modules available to dependents
target_include_directories(kwxFortran PUBLIC
    $<BUILD_INTERFACE:${CMAKE_BINARY_DIR}/modules>
)

# ###################### Examples #######################

set(EXAMPLE_TARGETS hello controls_demo demo)

# Windows manifest for Common Controls v6 and DPI awareness
if(WIN32)
    set(KWXF_RC_FILE ${CMAKE_CURRENT_SOURCE_DIR}/src/kwxFortran.rc)
endif()

foreach(example ${EXAMPLE_TARGETS})
    add_executable(${example} examples/${example}.f90 $<$<BOOL:${WIN32}>:${KWXF_RC_FILE}>)
    target_link_libraries(${example} PRIVATE kwxFortran kwxFFI)
    set_target_properties(${example} PROPERTIES
        RUNTIME_OUTPUT_DIRECTORY ${KWXF_BIN_DIR}/$<CONFIG>
    )
endforeach()

# Suppress console window for GUI apps (no WinMain — Fortran generates main())
if(WIN32)
    if(KWXF_MSVC_ABI)
        # MSVC/clang-cl linker flags
        foreach(example ${EXAMPLE_TARGETS})
            target_link_options(${example} PRIVATE "/SUBSYSTEM:WINDOWS" "/ENTRY:mainCRTStartup")
        endforeach()
    else()
        # MinGW linker flag (-mwindows sets subsystem and suppresses console)
        foreach(example ${EXAMPLE_TARGETS})
            target_link_options(${example} PRIVATE "-mwindows")
        endforeach()
    endif()
endif()

# ###################### Samples #######################

# Samples live in samples/<name>/<name>.f90. Only names whose entry file exists
# are built, so a sample that has not been ported yet never breaks configure.
set(SAMPLE_TARGETS access about animate archive artprov aui calendar caret collpane combo config console dataview debugrpt dialogs display dnd docview dragimag drawing erase event font grid helpdemo helpview htmlhelp htmlzip image internat ipc layout listctrl mdi menu minimal notebook
    popup preferences propgrid render ribbon richtext sashtest scroll secretstore shaped sound splash splitter statbar stc text thread toolbar treectrl treelist uiaction validate vscroll widget widgets wizard wrapsizer mediaplayer xrc)

# Samples that use the wxAppConsole lifecycle (kwxConsoleInitialize /
# kwxConsoleRun / kwxConsoleShutdown) are console-subsystem executables: they
# must keep stdout/stderr attached, so the GUI-subsystem linker flags below are
# not applied to them.
set(SAMPLE_CONSOLE_TARGETS archive console secretstore)

# Samples are EXCLUDE_FROM_ALL: a plain build of the default target builds the
# library and the examples but no sample. Build one sample with
#     cmake --build build-debug --target <name>
# (only that executable is relinked), or every sample on demand with
#     cmake --build build-debug --target all_samples
add_custom_target(all_samples)

foreach(sample ${SAMPLE_TARGETS})
    set(SAMPLE_SOURCE "${CMAKE_CURRENT_SOURCE_DIR}/samples/${sample}/${sample}.f90")
    if(EXISTS "${SAMPLE_SOURCE}")
        # A sample name can collide with another target name; such a sample
        # builds as "<name>_sample" so both targets can coexist.
        set(SAMPLE_TARGET ${sample})
        if(TARGET ${sample})
            set(SAMPLE_TARGET ${sample}_sample)
        endif()
        add_executable(${SAMPLE_TARGET} EXCLUDE_FROM_ALL ${SAMPLE_SOURCE} $<$<BOOL:${WIN32}>:${KWXF_RC_FILE}>)
        add_dependencies(all_samples ${SAMPLE_TARGET})
        target_link_libraries(${SAMPLE_TARGET} PRIVATE kwxFortran kwxFFI)
        set_target_properties(${SAMPLE_TARGET} PROPERTIES
            RUNTIME_OUTPUT_DIRECTORY ${KWXF_BIN_DIR}/$<CONFIG>
        )
        # Suppress console window for GUI apps (no WinMain — Fortran generates main())
        # Console samples keep the default console subsystem so stdout/stderr work.
        if(WIN32 AND NOT sample IN_LIST SAMPLE_CONSOLE_TARGETS)
            if(KWXF_MSVC_ABI)
                target_link_options(${SAMPLE_TARGET} PRIVATE "/SUBSYSTEM:WINDOWS" "/ENTRY:mainCRTStartup")
            else()
                target_link_options(${SAMPLE_TARGET} PRIVATE "-mwindows")
            endif()
        endif()
    endif()
endforeach()

# ###################### SDK Install #######################
# `cmake --install build-release --prefix <dir>` writes a relocatable SDK that a
# consumer project uses with find_package(kwxFortran): libraries, Fortran module
# files, wxWidgets static archives and headers, the Win32 manifest resource, the
# static runtime archives and a starter project. See docs/sdk.md.

include(CMakePackageConfigHelpers)

if(KWXF_WX_LIB_DIR AND EXISTS "${KWXF_WX_LIB_DIR}")
    get_filename_component(_kwxf_wx_variant "${KWXF_WX_LIB_DIR}" NAME)
endif()

# kwxFFI may be an imported target (prebuilt mode), so TARGET_FILE is the only
# portable way to name its archive.
install(TARGETS kwxFortran ARCHIVE DESTINATION lib)
install(FILES "$<TARGET_FILE:kwxFFI>" DESTINATION lib)

# Fortran module interface files. A .mod name matches the source file stem,
# except wx/kwxffi_gen.f90 which declares module kwxffi.
set(_kwxf_module_files "")
foreach(_kwxf_fortran_source IN LISTS FORTRAN_SOURCES)
    get_filename_component(_kwxf_stem "${_kwxf_fortran_source}" NAME_WE)
    if(_kwxf_stem STREQUAL "kwxffi_gen")
        set(_kwxf_stem "kwxffi")
    endif()
    list(APPEND _kwxf_module_files "${CMAKE_BINARY_DIR}/modules/${_kwxf_stem}.mod")
endforeach()
# OPTIONAL so a module whose source was not yet compiled does not fail install;
# a full build of kwxFortran produces every one of them.
install(FILES ${_kwxf_module_files} DESTINATION modules OPTIONAL)

# wxWidgets static archives, generated setup.h (mswu/) and public headers.
if(KWXF_WX_LIB_DIR AND EXISTS "${KWXF_WX_LIB_DIR}")
    if(KWXF_MSVC_ABI)
        file(GLOB _kwxf_wx_archives "${KWXF_WX_LIB_DIR}/*.lib")
    else()
        file(GLOB _kwxf_wx_archives "${KWXF_WX_LIB_DIR}/*.a")
    endif()
    install(FILES ${_kwxf_wx_archives} DESTINATION "wx/lib/${_kwxf_wx_variant}")
    if(EXISTS "${KWXF_WX_LIB_DIR}/mswu")
        install(DIRECTORY "${KWXF_WX_LIB_DIR}/mswu" DESTINATION "wx/lib/${_kwxf_wx_variant}")
    endif()
endif()
if(EXISTS "${WX_SRC_DIR}/include")
    install(DIRECTORY "${WX_SRC_DIR}/include/" DESTINATION wx/include)
endif()

# Win32 manifest resource: Common Controls v6 + PerMonitorV2 DPI awareness.
if(WIN32)
    install(FILES src/kwxFortran.rc src/kwxFortran.manifest DESTINATION rc)
endif()

# Static Fortran and C++ runtime archives. Bundling them lets
# kwxFortranConfig.cmake link a standalone executable (no libgfortran-5.dll or
# libc++.dll next to the .exe) without knowing the consumer's compiler paths.
set(_kwxf_runtime_files "")
if(NOT KWXF_MSVC_ABI)
    foreach(_kwxf_rt_name IN ITEMS
        libgfortran.a libquadmath.a libgcc_eh.a libgcc.a libwinpthread.a
        libc++.a libc++abi.a libunwind.a)
        set(_kwxf_rt_path "")
        foreach(_kwxf_rt_compiler IN ITEMS "${CMAKE_Fortran_COMPILER}" "${CMAKE_CXX_COMPILER}")
            execute_process(
                COMMAND "${_kwxf_rt_compiler}" "-print-file-name=${_kwxf_rt_name}"
                OUTPUT_VARIABLE _kwxf_rt_output
                OUTPUT_STRIP_TRAILING_WHITESPACE
                ERROR_QUIET
            )
            if(_kwxf_rt_output)
                get_filename_component(_kwxf_rt_candidate "${_kwxf_rt_output}" ABSOLUTE)
                if(EXISTS "${_kwxf_rt_candidate}")
                    set(_kwxf_rt_path "${_kwxf_rt_candidate}")
                    break()
                endif()
            endif()
        endforeach()
        if(_kwxf_rt_path)
            list(APPEND _kwxf_runtime_files "${_kwxf_rt_path}")
        else()
            message(STATUS "kwxFortran SDK: static runtime archive ${_kwxf_rt_name} not found; not bundled")
        endif()
    endforeach()
endif()
if(_kwxf_runtime_files)
    install(FILES ${_kwxf_runtime_files} DESTINATION runtime)
endif()

# Starter project, launcher script and the toolchain file the template presets use.
install(DIRECTORY template/ DESTINATION template)
install(FILES docs/sdk.md DESTINATION docs)
install(PROGRAMS scripts/kwxnew.cmd DESTINATION bin)
install(FILES scripts/kwxnew.cmake DESTINATION bin)
install(FILES cmake/gfortran-toolchain.cmake DESTINATION cmake)

# CMake package configuration.
string(REGEX MATCH "^[0-9]+" _kwxf_fortran_major "${CMAKE_Fortran_COMPILER_VERSION}")
if(KWXF_MSVC_ABI)
    set(_kwxf_fortran_lib_name "kwxFortran.lib")
    set(_kwxf_ffi_lib_name "kwxFFI.lib")
else()
    set(_kwxf_fortran_lib_name "libkwxFortran.a")
    set(_kwxf_ffi_lib_name "libkwxFFI.a")
endif()
configure_package_config_file(
    "${CMAKE_CURRENT_SOURCE_DIR}/cmake/kwxFortranConfig.cmake.in"
    "${CMAKE_BINARY_DIR}/kwxFortranConfig.cmake"
    INSTALL_DESTINATION lib/cmake/kwxFortran
)
write_basic_package_version_file(
    "${CMAKE_BINARY_DIR}/kwxFortranConfigVersion.cmake"
    VERSION ${PROJECT_VERSION}
    COMPATIBILITY SameMajorVersion
)
install(FILES
    "${CMAKE_BINARY_DIR}/kwxFortranConfig.cmake"
    "${CMAKE_BINARY_DIR}/kwxFortranConfigVersion.cmake"
    DESTINATION lib/cmake/kwxFortran
)

# ###################### Tests #######################

# tests/quick is an untracked scratch area with its own standalone CMake project.
# It is not part of this build — its CMakePresets.json configures a single-config
# Ninja tree (tests/quick/build-debug) by the same rules as the presets here, and
# it links the library artifacts of this tree, writing quick_main.exe to
# bin/<Config> exactly like a samples/<name> target. See tests/quick/CMakeLists.txt.
