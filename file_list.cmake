# Fortran and C++ source file lists for kwxFortran.
#
# kwxgen emits the bindings into wx/ as one module per class plus one module per
# wx area (kwxffi_<area>.f90, kwx_types_<area>.f90) and the umbrella modules
# kwxffi_gen.f90 / kwx_types.f90. That set changes whenever kwxgen runs against a
# different wxWidgets surface, so the glob uses CONFIGURE_DEPENDS: a new or
# removed generated file then re-runs CMake instead of silently changing the
# library's source list.
set( CXX_SOURCES
    src/kwxApp.cpp
)

file(GLOB _kwxf_generated_sources CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/wx/*.f90")
# kwxgen does not emit wx/wx_app.f90 (module wx_app is hand-written in
# src/wx_app.f90); keep such a file out of the list if one ever reappears.
list(REMOVE_ITEM _kwxf_generated_sources
    "${CMAKE_CURRENT_SOURCE_DIR}/wx/wx_app.f90")
set( FORTRAN_SOURCES
    ${_kwxf_generated_sources}
    src/wx_app.f90
)
