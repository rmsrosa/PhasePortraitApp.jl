module PortraitWeb

import WasmTarget
include("../strata/viewer.jl")
include("adapters.jl")
const OUT = joinpath(@__DIR__, "dist")
const SHIMS = joinpath(pkgdir(Strata), "examples/web/element_viewer/src/shims")
include(joinpath(SHIMS, "fonts.jl"))
include(joinpath(SHIMS, "sysinfo.jl"))

function browser_controls!(ui, v)
    begin_panel!(ui, "Van der Pol oscillator"; width=344f0, gap=8f0, padding=Edges(12f0))
    ui_label!(ui, "x' = y")
    ui_label!(ui, "y' = λ(1 - x²)y - x")
    λ = ui_slider!(ui, widget_id("lambda"), "λ", Float32(v.settings[1].value),
                   0f0, 5f0; width=260f0)
    v.settings[1] = Parameter("λ", λ, 0, 5)
    layer_controls!(ui, v)
    v.final_time = Float64(ui_slider!(ui, widget_id("time"), "Final time",
        Float32(v.final_time), 1f0, 48f0; width=260f0))
    v.failed && ui_label!(ui, "Trajectory unavailable."; color=COLORS[3])
    end_container!(ui)
end

struct Browser
    viewer::Viewer
    ui::UIContext
    list::DrawList
    fb::Framebuffer
end

reserve(n::Int32) = WasmTarget.linear_mem_ensure!(n)
function start(n::Int32)
    ui = UIContext(atlas_from_linear(n), InputState())
    return Browser(Viewer(system=PhasePortraitApp.DEFAULT_SYSTEM), ui, DrawList(16384), Framebuffer(1100,800))
end

function frame(b::Browser, x::Float32, y::Float32, flags::Int32)
    input = b.ui.input
    input.mouse_x = x
    input.mouse_y = y
    input.mouse_down = (flags & 1) != 0
    input.mouse_clicked = (flags & 2) != 0
    render!(b.list, b.viewer, b.ui, 1100f0, 800f0, AppMetrics(); panel! = browser_controls!)
    clear!(b.fb, b.ui.theme.bg)
    execute!(b.fb, b.list, b.ui.atlas)
    reserve(Int32(4length(b.fb.pixels)))
    for (i, p) in enumerate(b.fb.pixels)
        rgba = (p & 0xff00ff00) | ((p >> 16) & 0xff) | ((p & 0xff) << 16)
        WasmTarget.linear_mem_store_i32!(Int32(4(i-1)), reinterpret(Int32, rgba))
    end
    return Int32(length(b.viewer.cache.orbit.value))
end

function samples(b::Browser)
    paths = b.viewer.cache.orbit.value
    isempty(paths) && return Int32(0)
    path = last(paths)
    reserve(Int32(16length(path)))
    for (i, (x, y)) in enumerate(path)
        WasmTarget.linear_mem_store_f64!(Int32(16(i-1)), x)
        WasmTarget.linear_mem_store_f64!(Int32(16(i-1)+8), y)
    end
    return Int32(length(path))
end

damping(b::Browser) = Float64(b.viewer.settings[1].value)
mkpath(OUT)
println("Baking atlas")
flush(stdout)
write(joinpath(OUT, "atlas.bin"), encode_glass_atlas(bake_glass_atlas(joinpath(@__DIR__, "../strata"))))
const E = WasmTarget.Entry
entries = [E(reserve, (Int32,)), E(start, (Int32,)),
           E(frame, (Browser, Float32, Float32, Int32)), E(samples, (Browser,)), E(damping, (Browser,))]
println("Compiling")
flush(stdout)
@time bytes = WasmTarget.compile(entries; config=WasmTarget.Config(host_modules=["clock"]))
write(joinpath(OUT, "app.wasm"), bytes)
println(length(bytes), " bytes")
for file in ("index.html", "host.js", "worker.js")
    cp(joinpath(@__DIR__, file), joinpath(OUT, file); force=true)
end
end
