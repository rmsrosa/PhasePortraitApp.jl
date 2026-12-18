include("app.jl")

function smoke()
    viewer = Viewer()
    input = InputState()
    font = default_system_font_path()
    atlas = isempty(font) ? empty_sdf_atlas() : load_sdf_font(font; base_px=40, atlas_size=1536)
    ui = UIContext(atlas, input)
    list = DrawList(16384)
    fb = Framebuffer(1100, 800)
    function frame!()
        render!(list, viewer, ui, 1100f0, 800f0, AppMetrics())
        clear!(fb, ui.theme.bg)
        execute!(fb, list, atlas)
        return copy(fb.pixels)
    end
    frame!()
    initial = frame!()
    box = viewport(widget_rect(ui, CANVAS), viewer)
    @assert box.w > 200 && box.h > 200 && box.w/box.h ≈ 0.75f0
    input.mouse_x = box.x + box.w/4
    input.mouse_y = box.y + box.h/4
    input.mouse_clicked = true
    selected = frame!()
    @assert isapprox(collect(viewer.seed), [-1.5, 2.]; atol=1e-5)
    @assert selected != initial
    input.mouse_clicked = false
    viewer.time_input = TextBuffer("1.5")
    frame!()
    @assert viewer.final_time == 1.5 && length(only(viewer.cache.orbit.value)) == 76
    viewer.time_input = TextBuffer("")
    frame!()
    @assert viewer.final_time == 1.5
    viewer.time_input = TextBuffer("24")
    viewer.field = viewer.trajectory = viewer.nullclines = false
    @assert frame!() != selected
    viewer.equal = false
    viewer.limits = TextBuffer.(("-5","3","-1","6"))
    frame!()
    @assert viewer.bounds == (-5.,3.,-1.,6.)
    viewer.field = viewer.trajectory = viewer.nullclines = true
    viewer.limits = TextBuffer.(("2000", "3000", "-100", "100"))
    frame!()
    box = viewport(widget_rect(ui, CANVAS), viewer)
    input.mouse_x = box.x + box.w/2
    input.mouse_y = box.y + box.h/2
    input.mouse_clicked = true
    frame!()
    input.mouse_clicked = false
    @assert viewer.seed[1] > 2000 && viewer.failed
    viewer.limits = TextBuffer.(("", "3000", "-100", "100"))
    viewer.λ = 0f0
    frame!()
    @assert viewer.bounds == (2000.,3000.,-100.,100.) && !viewer.failed
    viewer.limits = TextBuffer.(("-1e-60", "1e-60", "-1e-60", "1e-60"))
    frame!()
    @assert viewer.bounds[1] == -1e-60
    println("Strata CPU rendering, selection, visibility and bounds passed")
    return initial
end

pixels = smoke()
