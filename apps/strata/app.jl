include("viewer.jl")
include("gestures.jl")

if abspath(PROGRAM_FILE) == @__FILE__
    config = AppConfig(; title="Phase portrait", width=1100, height=800)
    exit(run_app!(Viewer(), desktop_renderer(Navigation()); config, args=ARGS))
end
