# kwxnew.cmake - substitute @APP_NAME@ in a freshly copied kwxFortran template.
#
# Invoked by kwxnew.cmd:
#   cmake -DAPP_NAME=<name> -DPROJECT_DIR=<dir> [-DIDENT_OUT=<file>] -P kwxnew.cmake
#
# The display name is used verbatim; the Fortran identifier replaces every
# character that is not [A-Za-z0-9_] with '_' and prefixes 'app_' when the
# result would not start with a letter. When IDENT_OUT is given the identifier
# is written there so the launcher can name the executable without re-deriving
# the rules.

if(NOT DEFINED APP_NAME OR APP_NAME STREQUAL "")
    message(FATAL_ERROR "kwxnew.cmake: APP_NAME is required")
endif()
if(NOT DEFINED PROJECT_DIR OR PROJECT_DIR STREQUAL "")
    message(FATAL_ERROR "kwxnew.cmake: PROJECT_DIR is required")
endif()

set(kwxnew_ident "${APP_NAME}")
string(REGEX REPLACE "[^A-Za-z0-9_]" "_" kwxnew_ident "${kwxnew_ident}")
if(NOT kwxnew_ident MATCHES "^[A-Za-z_]")
    set(kwxnew_ident "app_${kwxnew_ident}")
endif()

foreach(kwxnew_file IN ITEMS "CMakeLists.txt" "src/main.f90")
    set(kwxnew_path "${PROJECT_DIR}/${kwxnew_file}")
    if(NOT EXISTS "${kwxnew_path}")
        message(FATAL_ERROR "kwxnew.cmake: expected template file ${kwxnew_path} is missing")
    endif()
    file(READ "${kwxnew_path}" kwxnew_text)
    string(REPLACE "@APP_NAME@" "${kwxnew_ident}" kwxnew_text "${kwxnew_text}")
    file(WRITE "${kwxnew_path}" "${kwxnew_text}")
endforeach()

if(DEFINED IDENT_OUT AND NOT IDENT_OUT STREQUAL "")
    file(WRITE "${IDENT_OUT}" "${kwxnew_ident}")
endif()

message(STATUS "kwxnew: initialized ${APP_NAME} (Fortran identifier: ${kwxnew_ident})")
