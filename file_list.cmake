# Fortran and C++ source file lists for kwxFortran.
#
# kwxgen emits every binding into wx/, including wx/wx_app.f90 (the app surface, written by
# `kwxgen generate-app`). No hand-written C++ or Fortran source is compiled here any more:
# the kwxApp_* bridge lives in kwxFFI (include/kwxapp_host.h), so CXX_SOURCES stays defined
# but empty — an empty list expands harmlessly in CMakeLists.txt.
set( CXX_SOURCES
)

# The glob uses CONFIGURE_DEPENDS: a new or removed generated file then re-runs CMake instead
# of silently changing the library's source list.
file(GLOB _kwxf_generated_sources CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/wx/*.f90")
set( FORTRAN_SOURCES
    ${_kwxf_generated_sources}
)
