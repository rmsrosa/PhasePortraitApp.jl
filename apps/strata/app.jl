include("viewer.jl")
include("figure.jl")
include("gestures.jl")

if abspath(PROGRAM_FILE) == @__FILE__
    # Cocoa otherwise marks trackpad contacts as synthetic mouse touches,
    # which SDL2 normally discards. This hint is read during video init.
    if Sys.isapple()
        Strata.@_sdl_ccall(:SDL_SetHintWithPriority, Cint, (Cstring, Cstring, Cint),
                           "SDL_TRACKPAD_IS_TOUCH_ONLY", "1", Cint(0))
    end
    config = AppConfig(; title="PhasePortraitApp.jl $APP_VERSION", width=1100, height=800)
    exit(run_app!(Viewer(), desktop_renderer(Navigation()); config, args=ARGS))
end
