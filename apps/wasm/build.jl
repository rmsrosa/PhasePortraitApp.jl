module PortraitWeb

import WasmTarget
include("../strata/viewer.jl")
include("adapters.jl")
const OUT = joinpath(@__DIR__, "dist")
const SHIMS = joinpath(pkgdir(Strata), "examples/web/element_viewer/src/shims")
include(joinpath(SHIMS, "fonts.jl"))
include(joinpath(SHIMS, "sysinfo.jl"))

struct Browser
    viewer::Viewer
    ui::UIContext
    list::DrawList
    fb::Framebuffer
end

include("editor.jl")
include("figure.jl")

reserve(n::Int32) = WasmTarget.linear_mem_ensure!(n)
function start(n::Int32)
    ui = UIContext(atlas_from_linear(n), InputState())
    return Browser(Viewer(system=PhasePortraitApp.DEFAULT_SYSTEM), ui, DrawList(16384), Framebuffer(1100,800))
end

function frame(b::Browser, x::Float32, y::Float32, flags::Int32, wheel::Float32,
               panel_height::Float32, touch_scale::Float32)
    input = b.ui.input
    input.wheel_y = wheel
    input.mouse_x = x
    input.mouse_y = y
    input.mouse_down = (flags & 1) != 0
    input.mouse_clicked = (flags & 2) != 0
    b.viewer.grab_only = (flags & 4) != 0
    b.viewer.drag.touch_scale = touch_scale > 0 ? touch_scale : 1f0
    panel!(ui, v) = browser_controls!(ui, v, panel_height)
    # A selection closes the list for the next frame while this frame still draws it.
    list_visible = b.viewer.examples_open
    render!(b.list, b.viewer, b.ui, 1100f0, 800f0, AppMetrics(); panel!)
    publish_fields(b, list_visible)
    publish_figure(b.viewer)
    clear!(b.fb, b.ui.theme.bg)
    execute!(b.fb, b.list, b.ui.atlas)
    reserve(Int32(4length(b.fb.pixels)))
    for (i, p) in enumerate(b.fb.pixels)
        rgba = (p & 0xff00ff00) | ((p >> 16) & 0xff) | ((p & 0xff) << 16)
        WasmTarget.linear_mem_store_i32!(Int32(4(i-1)), reinterpret(Int32, rgba))
    end
    v = b.viewer
    if v.screen == 2
        return v.diagram.trajectory ? Int32(length(v.diagram.seeds)) : Int32(0)
    end
    v.screen == 3 && return Int32(length(v.line.line.value.orbits))
    return Int32(length((v.screen == 4 ? v.timeplot.cache : v.cache).orbit.value))
end

function samples(b::Browser)
    v = b.viewer
    if v.screen == 2
        ed = v.diagram
        ed.trajectory && !isempty(ed.seeds) || return Int32(0)
        path = last(diagram_orbits!(ed.model, ed.seeds, DIRECTIONS[ed.direction])).path
    else
        paths = v.screen == 3 ? v.line.line.value.orbits :
                (v.screen == 4 ? v.timeplot.cache : v.cache).orbit.value
        isempty(paths) && return Int32(0)
        path = last(paths)
    end
    reserve(Int32(16length(path)))
    for (i, (x, y)) in enumerate(path)
        WasmTarget.linear_mem_store_f64!(Int32(16(i-1)), x)
        WasmTarget.linear_mem_store_f64!(Int32(16(i-1)+8), y)
    end
    return Int32(length(path))
end

example_index(b::Browser) = example_selection(b.viewer) - Int32(1)

function parameters(b::Browser)
    settings = b.viewer.screen >= 3 ? scalar_editor(b.viewer).settings : b.viewer.settings
    reserve(Int32(8length(settings)))
    for (i, p) in enumerate(settings)
        WasmTarget.linear_mem_store_f64!(Int32(8(i-1)), p.value)
    end
    return Int32(length(settings))
end

mkpath(OUT)
println("Baking atlas")
flush(stdout)
# Bake the UI literals and user-defined Greek parameter names in one pass.
literals = scan_src_literals(joinpath(@__DIR__, "../strata"))
append!(literals, UInt32.(collect("ΑΒΓΔΕΖΗΘΙΚΛΜΝΞΟΠΡΣΤΥΦΧΨΩαβγδεζηθικλμνξοπρςστυφχψω")))
charset = String(Char.(charset_v1(literals)))
atlas = load_atlas(bake_atlas(default_system_font_path(), 40, charset)...)
check_literal_glyphs!(atlas, literals)
write(joinpath(OUT, "atlas.bin"), encode_glass_atlas(atlas))
const E = WasmTarget.Entry
entries = [E(reserve, (Int32,)), E(start, (Int32,)),
           E(frame, (Browser, Float32, Float32, Int32, Float32, Float32, Float32)), E(edit, (Browser, Int32, Int32)),
           E(navigate, (Browser, Float64, Float64, Float64, Float64)),
           E(samples, (Browser,)), E(example_index, (Browser,)), E(parameters, (Browser,))]
println("Compiling")
flush(stdout)
@time bytes = WasmTarget.compile(entries; config=WasmTarget.Config(host_modules=["clock", "editor"]))
write(joinpath(OUT, "app.wasm"), bytes)
println(length(bytes), " bytes")
for file in ("index.html", "host.js", "worker.js")
    cp(joinpath(@__DIR__, file), joinpath(OUT, file); force=true)
end
cp(joinpath(@__DIR__, "../gestures.js"), joinpath(OUT, "gestures.js"); force=true)
cp(joinpath(@__DIR__, "../tikz.js"), joinpath(OUT, "tikz.js"); force=true)
cp(joinpath(@__DIR__, "../export.js"), joinpath(OUT, "export.js"); force=true)
end
