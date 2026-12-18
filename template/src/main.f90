! main.f90 - starter wxWidgets application in Fortran.
!
! Uses the wrapper layer (wx_* modules) and the umbrella modules kwx_types and
! kwxffi. See the kwxFortran README for the naming conventions.

module @APP_NAME@_handlers
    use, intrinsic :: iso_c_binding
    use wx_events
    implicit none

    integer, save :: click_count = 0

contains

    subroutine on_button_click(fun, data, evt) bind(C)
        type(c_ptr), value :: fun, data, evt

        click_count = click_count + 1
        print '(A,I0)', 'Button clicked! Count: ', click_count
    end subroutine on_button_click

end module @APP_NAME@_handlers

program @APP_NAME@
    use, intrinsic :: iso_c_binding
    use wx_app
    use wx_frame
    use wx_panel, only: wx_panel_create
    use wx_button, only: wx_button_create
    use wx_static_text, only: wx_static_text_create
    use wx_box_sizer, only: wx_box_sizer_create
    use wx_sizer, only: wx_sizer_add_window, wx_sizer_add_stretch_spacer, &
        wx_sizer_set_size_hints
    use wx_window, only: wx_window_set_sizer, wx_window_center, wx_window_show
    use wx_events
    use kwx_types
    use kwxffi, only: wxVERTICAL, wxALL, wxEXPAND, wxALIGN_CENTER, wxEVT_BUTTON, &
        wxID_ANY, wxDEFAULT_FRAME_STYLE, wxSTB_DEFAULT_STYLE, wxBOTH
    use @APP_NAME@_handlers
    implicit none

    type(wxWindow_t)     :: no_parent
    type(wxFrame_t)      :: frame
    type(wxStatusBar_t)  :: status_bar
    type(wxPanel_t)      :: panel
    type(wxBoxSizer_t)   :: main_sizer
    type(wxStaticText_t) :: label
    type(wxButton_t)     :: button
    integer :: exit_code
    logical :: shown

    if (.not. wx_initialize()) stop 1
    call wx_set_app_name("@APP_NAME@")

    no_parent%ptr = c_null_ptr
    frame = wx_frame_create(no_parent, wxID_ANY(), "@APP_NAME@", &
        -1_c_int, -1_c_int, 400_c_int, 300_c_int, wxDEFAULT_FRAME_STYLE())
    if (.not. frame%is_valid()) stop 1

    panel = wx_panel_create(frame, wxID_ANY(), -1_c_int, -1_c_int, &
        -1_c_int, -1_c_int, 0_c_int)
    if (.not. panel%is_valid()) stop 1

    main_sizer = wx_box_sizer_create(wxVERTICAL())

    label = wx_static_text_create(panel, wxID_ANY(), &
        "Hello, World from Fortran!", -1_c_int, -1_c_int, -1_c_int, -1_c_int, 0_c_int)
    call wx_sizer_add_window(main_sizer, label, 0_c_int, wxALL(), 10_c_int, c_null_ptr)

    button = wx_button_create(panel, wxID_ANY(), "Click Me!", &
        -1_c_int, -1_c_int, -1_c_int, -1_c_int, 0_c_int)
    call wx_sizer_add_window(main_sizer, button, 0_c_int, &
        ior(wxALIGN_CENTER(), wxALL()), 10_c_int, c_null_ptr)

    call wx_connect(button, wxEVT_BUTTON(), on_button_click)
    call wx_sizer_add_stretch_spacer(main_sizer, 1_c_int)
    call wx_window_set_sizer(panel, main_sizer, .false.)
    call wx_sizer_set_size_hints(main_sizer, frame)

    call wx_window_center(frame, wxBOTH())
    status_bar = wx_frame_create_status_bar(frame, 1_c_int, &
        wxSTB_DEFAULT_STYLE(), 0_c_int)
    call wx_frame_set_status_text(frame, "Click the button!", 0_c_int)

    call wx_set_top_window(frame)
    shown = wx_window_show(frame)

    exit_code = wx_main_loop()
    call wx_shutdown()
end program @APP_NAME@
