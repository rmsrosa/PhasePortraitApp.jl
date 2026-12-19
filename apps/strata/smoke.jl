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
    # A dash must span multiple short contour segments and leave a gap.
    for step in (2, 28)
        reset!(list)
        clear!(fb, ui.theme.bg)
        path = Point[(x, 10.) for x in 0:step:56]
        draw_path!(list, path, (0.,56.,0.,20.), Float32, Float32, COLORS[2], 2f0; dashed=true)
        execute!(fb, list, atlas)
        row = @view fb.pixels[10 * fb.width + 1:10 * fb.width + 56]
        @assert row[4] != row[11] && row[4] == row[18]
    end
    frame!()
    initial = frame!()
    box = viewport(widget_rect(ui, CANVAS), viewer)
    @assert box.w > 200 && box.h > 200 && box.w/box.h ≈ 0.75f0
    # A direct pinch moves the old quarter point to 3/8 across the plot.
    nav = Navigation()
    start = copy(viewer.seeds)
    orbit = only(viewer.cache.orbit.value)
    x, y = box.x + box.w/4, box.y + box.h/4
    finger = Contacts(1, true, 1, x, y, 0)
    pair = Contacts(1, true, 2, x, y, 50)
    moved = Contacts(1, true, 2, x + box.w/8, y + box.h/8, 100)
    input.mouse_clicked = true
    for f in (finger, pair, moved, finger, nothing)
        navigate_input!(nav, viewer, box, input, f)
        @assert !input.mouse_clicked
    end
    frame!()
    @assert viewer.bounds == (-2.625, 0.375, -0.5, 3.5)
    @assert viewer.seeds == start && only(viewer.cache.orbit.value) === orbit
    @assert parsebounds(map(text_buffer_string, viewer.inputs)) == viewer.bounds
    # Reverse the transformation and check pointer-anchored indirect zoom.
    for f in (moved, pair, nothing)
        navigate_input!(nav, viewer, box, input, f)
    end
    @assert viewer.bounds == Portrait().bounds
    input.mouse_x, input.mouse_y = x, y
    for distance in (50, 100, 50)
        f = Contacts(2, false, 2, 10, 20, distance)
        navigate_input!(nav, viewer, box, input, f)
        @assert cursor_point(box, viewer.bounds, input) == (-1.5, 2.)
        if distance == 100
            @assert viewer.bounds == (-2.25, 0.75, -1., 3.)
        end
    end
    navigate_input!(nav, viewer, box, input, nothing)
    @assert viewer.bounds == Portrait().bounds
    input.wheel_x, input.wheel_y = 1, -1
    navigate_input!(nav, viewer, box, input, nothing)
    @assert viewer.bounds[1] > -3 && viewer.bounds[3] < -4
    input.key_mod = Strata.MOD_CTRL
    input.wheel_y = 1
    navigate_input!(nav, viewer, box, input, nothing)
    @assert viewer.bounds[2]-viewer.bounds[1] < 6
    input.mouse_x = box.x - 1
    previous = viewer.bounds
    navigate_input!(nav, viewer, box, input, nothing)
    navigate!(viewer, Inf, 0., 0.)
    navigate!(viewer, 0., 0., 0.)
    navigate!(viewer, 1., floatmax(Float64), 0.)
    @assert viewer.bounds == previous
    input.wheel_x = input.wheel_y = input.key_mod = 0
    navigate_input!(nav, viewer, box, input, finger)
    navigate_input!(nav, viewer, box, input, nothing)
    @assert input.mouse_clicked && input.mouse_x == x && input.mouse_y == y
    input.mouse_clicked = false
    viewer.bounds = Portrait().bounds
    viewer.inputs = TextBuffer.(string.(collect(viewer.bounds)))
    input.mouse_x = box.x - 1
    input.mouse_y = box.y + box.h/2
    @assert isnothing(cursor_point(box, viewer.bounds, input))
    input.mouse_x = box.x + box.w/4
    input.mouse_y = box.y + box.h/4
    input.mouse_clicked = true
    @assert cursor_point(box, viewer.bounds, input) == (-1.5, 2.)
    selected = frame!()
    @assert isapprox(collect(last(viewer.seeds)), [-1.5, 2.]; atol=1e-5)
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
    viewer.inputs .= TextBuffer.(("-5","3","-1","6"))
    frame!()
    @assert viewer.bounds == (-5.,3.,-1.,6.)
    viewer.field = viewer.trajectory = viewer.nullclines = true
    viewer.inputs .= TextBuffer.(("2000", "3000", "-100", "100"))
    frame!()
    box = viewport(widget_rect(ui, CANVAS), viewer)
    input.mouse_x = box.x + box.w/2
    input.mouse_y = box.y + box.h/2
    input.mouse_clicked = true
    frame!()
    input.mouse_clicked = false
    @assert last(viewer.seeds)[1] > 2000 && viewer.failed
    viewer.inputs .= TextBuffer.(("", "3000", "-100", "100"))
    viewer.settings[1] = Parameter("λ", 0, 0, 5)
    frame!()
    @assert viewer.bounds == (2000.,3000.,-100.,100.) && !viewer.failed
    viewer.inputs .= TextBuffer.(("-1e-60", "1e-60", "-1e-60", "1e-60"))
    frame!()
    @assert viewer.bounds[1] == -1e-60
    function click_widget(key)
        rect = widget_rect(ui, widget_id(key))
        @assert rect.w > 0 && rect.h > 0
        input.mouse_x = rect.x + rect.w/2
        input.mouse_y = rect.y + rect.h/2
        input.mouse_clicked = true
        frame!()
        input.mouse_clicked = false
        frame!()
    end
    viewer.inputs .= TextBuffer.(("-3", "3", "-4", "4"))
    frame!()
    click_widget("parameter_limit2:1")
    @assert only(viewer.settings).hi == 6
    click_widget("limit2:1")
    @assert viewer.bounds[2] == 4
    function scroll_controls(amount)
        input.mouse_x = input.mouse_y = 100f0
        input.wheel_y = amount
        frame!()
        input.wheel_y = 0f0
        for _ in 1:20
            frame!()
        end
    end
    scroll_controls(-12f0)
    click_widget("final_time:-1")
    @assert viewer.final_time == 23
    click_widget("clear")
    @assert isempty(viewer.seeds) && isempty(viewer.cache.orbit.value)
    @assert !viewer.failed
    viewer.mode = 2
    box = viewport(widget_rect(ui, CANVAS), viewer)
    input.mouse_y = box.y + box.h/2
    for fraction in (0.25f0, 0.75f0)
        input.mouse_x = box.x + box.w * fraction
        input.mouse_clicked = true
        frame!()
        input.mouse_clicked = false
        frame!()
    end
    @assert length(viewer.cache.orbit.value) == 2
    series = collect(visible_orbits(viewer.cache, viewer.seeds, ORBIT_COLORS))
    @assert last(series[1]) != last(series[2])
    @assert all(color -> color != FIXED_COLOR && !(color in COLORS), ORBIT_COLORS)
    viewer.mode = 1
    frame!()
    @assert length(viewer.cache.orbit.value) == 1
    scroll_controls(12f0)
    click_widget("examples")
    menu = widget_rect(ui, widget_id("examples"))
    # Fourth entry in the Strata popup (4 px gap, 4 px padding, 30 px rows).
    input.mouse_y = menu.y + menu.h + 8f0 + 3.5f0 * 30f0
    input.mouse_clicked = true
    frame!()
    input.mouse_clicked = false
    frame!()
    @assert length(viewer.settings) == 3
    @assert length(viewer.cache.roots.value) == 3
    click_widget("rhsx")
    viewer.equations = (TextBuffer("x-k"), TextBuffer("-y"))
    input.last_key = Strata.KEY_RETURN
    frame!()
    input.last_key = 0
    @assert only(viewer.settings).name == "k"
    viewer.equations = (TextBuffer("sin("), TextBuffer("-y"))
    input.last_key = Strata.KEY_TAB
    frame!()
    input.last_key = 0
    @assert !isempty(viewer.edit_error) && viewer.system.rhs[1] == "x-k"
    viewer.equations = (TextBuffer("x"), TextBuffer("-y"))
    click_widget("rhsy")
    click_widget("rhsx")
    @assert isempty(viewer.settings) && isempty(viewer.edit_error)
    viewer.equations = (TextBuffer("x"), TextBuffer("v-y"))
    click_widget("apply")
    @assert only(viewer.settings).name == "v"
    println("Strata CPU rendering, selection, visibility and bounds passed")
    return initial
end

pixels = smoke()
