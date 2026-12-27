include("app.jl")

function smoke()
    version = "v$(pkgversion(PhasePortraitApp))"
    names = ("Planar system", "Bifurcation", "Phase line", "Non-autonomous")
    for (name, title, lines) in zip(names, VIEW_TITLES, TAB_LINES)
        @assert startswith(title, "$name  $version")
        @assert join(lines, endswith(first(lines), "-") ? "" : " ") == name
    end
    viewer = Viewer()
    input = InputState()
    font = default_system_font_path()
    atlas = isempty(font) ? empty_sdf_atlas() : load_sdf_font(font; base_px=40, atlas_size=1536)
    ui = UIContext(atlas, input)
    list = DrawList(16384)
    fb = Framebuffer(1100, 800)
    links = String[]
    footer!(ui) = repository_button!(ui, url -> push!(links, url))
    panel!(ui, v) = controls!(ui, v; footer!)
    function frame!(height=800f0)
        render!(list, viewer, ui, 1100f0, height, AppMetrics(); panel!)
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
    finger = Contacts(1, true, 1, x, y, 0, 0)
    pair = Contacts(1, true, 2, x, y, 50, 50)
    moved = Contacts(1, true, 2, x + box.w/8, y + box.h/8, 100, 100)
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
        f = Contacts(2, false, 2, 10, 20, distance, distance)
        navigate_input!(nav, viewer, box, input, f)
        @assert cursor_point(box, viewer.bounds, input) == (-1.5, 2.)
        if distance == 100
            @assert viewer.bounds == (-2.25, 0.75, -1., 3.)
        end
    end
    navigate_input!(nav, viewer, box, input, nothing)
    @assert viewer.bounds == Portrait().bounds
    @assert viewer.equal
    # Slightly uneven parallel motion still pans without zooming.
    pan = Contacts(2, false, 2, x + box.w/8, y + box.h/8, 50.2, 0)
    resting = Contacts(2, false, 2, x, y, 50, 0)
    for f in (resting, pan, resting, nothing)
        navigate_input!(nav, viewer, box, input, f)
        @assert viewer.equal
        if f === pan
            @assert viewer.bounds == (-3.75, 2.25, -3., 5.)
        end
    end
    @assert viewer.bounds == Portrait().bounds
    # The scale on the weaker axis interpolates with the angle of motion.
    for direct in (true, false), equal in (true, false)
        for (vx, vy, kx, ky) in ((30, 0, 0.5, 1.0), (0, 30, 1.0, 0.5),
                                  (30, 30, 0.5, 0.5), (30, -30/sqrt(3), 0.5, sqrt(0.5)))
            viewer.equal = equal
            initial_pair = Contacts(2, direct, 2, x, y, vx, vy)
            spread = Contacts(2, direct, 2, x, y, 2vx, 2vy)
            for f in (initial_pair, spread)
                navigate_input!(nav, viewer, box, input, f)
            end
            a, b, c, d = viewer.bounds
            if equal
                @assert b-a ≈ 3 && d-c ≈ 4
            else
                @assert b-a ≈ 6kx && d-c ≈ 8ky
            end
            @assert viewer.equal == equal
            area = viewport(widget_rect(ui, CANVAS), viewer)
            if equal
                @assert area.w ≈ box.w && area.h ≈ box.h
                @assert isapprox(area.w / (b-a), area.h / (d-c); rtol=1e-6)
            end
            @assert cursor_point(box, viewer.bounds, input) == (-1.5, 2.)
            @assert parsebounds(map(text_buffer_string, viewer.inputs)) == viewer.bounds
            for f in (initial_pair, nothing)
                navigate_input!(nav, viewer, box, input, f)
            end
            @assert all(isapprox.(viewer.bounds, Portrait().bounds))
        end
    end
    @assert viewer.seeds == start
    viewer.equal = true
    input.wheel_x, input.wheel_y = 1, -1
    navigate_input!(nav, viewer, box, input, nothing)
    @assert viewer.bounds[1] > -3 && viewer.bounds[3] < -4
    input.key_mod = Strata.MOD_CTRL
    input.wheel_y = 1
    navigate_input!(nav, viewer, box, input, nothing)
    @assert viewer.bounds[2]-viewer.bounds[1] < 6
    previous = viewer.bounds
    # Shift can redirect the wheel delta to x even with contacts present.
    input.key_mod = Strata.MOD_CTRL | Strata.MOD_SHIFT
    input.wheel_y = 0
    navigate_input!(nav, viewer, box, input, resting)
    a, b, c, d = viewer.bounds
    @assert (b-a)/(d-c) ≈ 0.75 && viewer.bounds != previous
    viewer.equal = false
    previous = viewer.bounds
    navigate_input!(nav, viewer, box, input, resting)
    @assert viewer.bounds[3:4] == previous[3:4] && viewer.bounds[1] != previous[1]
    previous = viewer.bounds
    input.key_mod = Strata.MOD_CTRL | Strata.MOD_ALT
    input.wheel_x, input.wheel_y = 0, 1
    navigate_input!(nav, viewer, box, input, nothing)
    @assert viewer.bounds[1:2] == previous[1:2] && viewer.bounds[3] != previous[3]
    input.mouse_x = box.x - 1
    previous = viewer.bounds
    navigate_input!(nav, viewer, box, input, nothing)
    navigate!(viewer, 1., Inf, 0., 0.)
    navigate!(viewer, 0., 1., 0., 0.)
    navigate!(viewer, 1., 1., floatmax(Float64), 0.)
    @assert viewer.bounds == previous
    input.wheel_x = input.wheel_y = input.key_mod = 0
    navigate_input!(nav, viewer, box, input, finger)
    navigate_input!(nav, viewer, box, input, nothing)
    @assert input.mouse_clicked && input.mouse_x == x && input.mouse_y == y
    input.mouse_clicked = false
    viewer.equal = true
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
    function click_widget(key, fraction=0.5f0)
        rect = widget_rect(ui, widget_id(key))
        @assert rect.w > 0 && rect.h > 0
        input.mouse_x = rect.x + rect.w*fraction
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
    click_widget("repository")
    @assert only(links) == "https://github.com/rmsrosa/PhasePortraitApp.jl"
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
    # At λ=0 the first orbit is a circle with radius 1.25. Grab near
    # its top with the markers hidden, well away from its starting point.
    viewer.show_starts = false
    previous_seeds = copy(viewer.seeds)
    unchanged = last(viewer.cache.orbit.value)
    input.mouse_x = box.x + box.w*3/7
    input.mouse_y = box.y + box.h*(4-1.25f0)/8 + 4
    input.mouse_clicked = input.mouse_down = true
    frame!()
    @assert viewer.drag.index == 1 && viewer.seeds == previous_seeds
    input.mouse_clicked = false
    input.mouse_y = box.y + box.h/2
    input.mouse_x = box.x + box.w/2
    frame!()
    @assert viewer.seeds == [(0.5,0.), previous_seeds[2]]
    @assert first(first(viewer.cache.orbit.value)) == (0.5,0.)
    @assert last(viewer.cache.orbit.value) === unchanged
    input.mouse_down = false
    frame!()
    input.mouse_x += 25
    frame!()
    @assert viewer.drag.index == 0 && first(viewer.seeds) == (0.5,0.)
    viewer.show_starts = true
    viewer.mode = 1
    frame!()
    @assert length(viewer.cache.orbit.value) == 1
    scroll_controls(12f0)
    click_widget("examples")
    @assert viewer.examples_open
    click_widget("example_4")
    @assert !viewer.examples_open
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
    function choose_view(fraction)
        r = widget_rect(ui, widget_id("view_mode"))
        input.mouse_x = r.x + r.w * fraction
        input.mouse_y = r.y + r.h/2
        input.mouse_clicked = true
        frame!()
        input.mouse_clicked = false
        frame!()
    end
    old_bounds, old_seeds = viewer.bounds, copy(viewer.seeds)
    # Switch between independent scalar editors before restoring the planar plot.
    choose_view(0.625f0)
    @assert viewer.screen == 3
    @assert length(viewer.line.line.value.roots) == 3
    @assert length(viewer.line.line.value.orbits) == 4
    @assert viewer.line.show_graph
    line_data = viewer.line.line.value
    click_widget("ode_graph")
    @assert !viewer.line.show_graph && viewer.line.line.value === line_data
    viewer.line.equation = TextBuffer("(x-0.25)^2")
    click_widget("apply_ode")
    @assert only(viewer.line.line.value.roots)[1] ≈ 0.25
    choose_view(0.875f0)
    @assert viewer.screen == 4
    timed = viewer.timeplot
    @assert length(timed.cache.orbit.value) == 2
    @assert all(!isempty, timed.cache.curves.value)
    box = viewport(widget_rect(ui, CANVAS), viewer)
    input.mouse_x, input.mouse_y = box.x + box.w/4, box.y + box.h/4
    input.mouse_clicked = true
    frame!()
    input.mouse_clicked = false
    frame!()
    @assert length(timed.seeds) == 2 && last(timed.seeds) == (-3.,1.5)
    @assert length(timed.cache.orbit.value) == 4
    click_widget("critical")
    @assert !timed.critical && timed.inflection
    choose_view(0.625f0)
    @assert only(viewer.line.line.value.roots)[1] ≈ 0.25
    @assert !viewer.line.show_graph
    click_widget("ode_graph")
    @assert viewer.line.show_graph
    choose_view(0.125f0)
    @assert viewer.bounds == old_bounds && viewer.seeds == old_seeds
    println("Phase line and non-autonomous trajectories passed")
    choose_view(0.375f0)
    @assert viewer.screen == 2 && !equal_units(viewer)
    ed = viewer.diagram
    diagram_image = frame!()
    @assert diagram_image != initial
    @assert (1., 1.) in diagram!(ed.model).stable
    click_widget("diagram_field")
    @assert !ed.field && frame!() != diagram_image
    click_widget("diagram_field")
    box = viewport(widget_rect(ui, CANVAS), viewer)
    function diagram_click(p, x)
        input.mouse_x = box.x + box.w * (p+2)/4
        input.mouse_y = box.y + box.h * (2-x)/4
        input.mouse_clicked = true
        frame!()
        input.mouse_clicked = false
        frame!()
    end
    diagram_click(0f0, 0f0)
    @assert ed.inspected == (0.,0.) && isempty(ed.seeds)
    diagram_click(1f0, 0.25f0)
    diagram_click(-1f0, 1.5f0)
    @assert ed.seeds == [(1.,0.25), (-1.,1.5)]
    up, down = diagram_orbits!(ed.model, ed.seeds)
    @assert last(up.path)[2] ≈ 0.94 && last(down.path)[2] ≈ 0.06
    @assert !isempty(arrow_indices(up.path, plot_bounds(viewer)))
    @assert !isempty(arrow_indices(down.path, plot_bounds(viewer)))
    scroll_controls(-20f0)
    click_widget("hold_parameter")
    diagram_click(0.25f0, -1.5f0)
    @assert ed.hold_parameter && last(ed.seeds) == (-1.,-1.5)
    pop!(ed.seeds)
    frame!()
    with_starts = frame!()
    click_widget("show_starts")
    @assert !viewer.show_starts && frame!() != with_starts
    @assert last(diagram_orbits!(ed.model, ed.seeds)).path === down.path
    diagram_click(1f0, 0.625f0)
    @assert ed.seeds == [(1.,0.25), (-1.,1.5)]
    input.mouse_clicked = input.mouse_down = true
    frame!()
    input.mouse_clicked = false
    input.mouse_x, input.mouse_y = box.x+box.w/2, box.y+box.h*3/8
    frame!()
    input.mouse_down = false
    frame!()
    @assert ed.seeds == [(1.,0.5), (-1.,1.5)]
    @assert last(ed.model.orbits.value).path === down.path
    click_widget("show_starts")
    scroll_controls(20f0)
    click_widget("diagram_orbit")
    @assert !ed.trajectory && ed.field
    click_widget("diagram_orbit")
    ed.mode = 1
    frame!()
    @assert ed.seeds == [(-1.,1.5)]
    diagram_click(1f0, -0.25f0)
    @assert ed.seeds == [(1.,-0.25)]
    click_widget("clear")
    @assert isempty(ed.seeds)
    diagram_click(1f0, -0.25f0)
    println("Vertical field, forward arrows and diagram orbit controls passed")
    click_widget("scalar_examples")
    @assert viewer.examples_open
    click_widget("example_3")
    @assert !viewer.examples_open
    @assert frame!() != diagram_image
    @assert ed.model.rhs == "λ-x^2" && isempty(ed.seeds)
    ed.equation = TextBuffer("a*x-b")
    click_widget("apply_scalar")
    @assert length(ed.model.settings) == 2
    click_widget("sweep")
    menu = widget_rect(ui, widget_id("sweep"))
    input.mouse_y = menu.y + menu.h + 8f0 + 1.5f0 * 30f0
    input.mouse_clicked = true
    frame!()
    input.mouse_clicked = false
    frame!()
    @assert ed.model.sweep == 2
    ed.fixed[1] = TextBuffer("-2")
    ed.inputs[1] = TextBuffer("-5")
    frame!()
    @assert plot_bounds(viewer) == (-5., 2., -2., 2.)
    old = diagram!(ed.model)
    @assert !isempty(old.stable) && isempty(old.unstable)
    ed.equation = TextBuffer("a+y")
    click_widget("apply_scalar")
    @assert !isempty(ed.error) && diagram!(ed.model) === old
    ed.inputs[1] = TextBuffer("")
    frame!()
    @assert plot_bounds(viewer)[1] == -5.
    navigate!(viewer, 0.5, 1., 0., 0.)
    frame!()
    @assert plot_bounds(viewer)[2] == -1.5
    choose_view(0.125f0)
    @assert viewer.screen == 1 && viewer.system.rhs == ("x", "v-y")
    @assert viewer.bounds == old_bounds && viewer.seeds == old_seeds
    println("Bifurcation editor, parameter sweep and phase portrait restoration passed")
    load_example!(viewer, EXAMPLES[6])
    viewer.selection = 7
    viewer.inputs = bound_buffers((-1.7,1.7,-1.7,1.7))
    viewer.seeds = Point[(0.3,0.6)]
    classic = frame!()
    click_widget("plot_style")
    @assert viewer.style == 2 && frame!() != classic
    box = viewport(widget_rect(ui, CANVAS), viewer)
    diagram_click(0f0, 0f0)
    @assert viewer.inspected == (0.,0.) && viewer.seeds == [(0.3,0.6)]
    @assert length(viewer.cache.analysis.value) == 9
    ed.model = Bifurcation("λ*x+x^3-x^5")
    ed.equation = TextBuffer(ed.model.rhs)
    refresh_diagram!(ed)
    choose_view(0.375f0)
    before_slice = frame!()
    click_widget("slice")
    @assert ed.show_slice && frame!() != before_slice
    paths = branches!(ed.model)
    ed.fraction = 0.475f0
    colored = frame!()
    @assert length(ed.model.slice.value.stable) == 3
    @assert length(ed.model.slice.value.unstable) == 2
    viewer.style = 3
    @assert frame!() != colored && branches!(ed.model) === paths
    println("Strogatz, monochrome, equilibrium inspection and parameter slice passed")
    choose_view(0.125f0)
    viewer.style = 1
    load_example!(viewer, EXAMPLES[5])
    viewer.selection = 6
    viewer.time_input = TextBuffer("1")
    viewer.trajectory = true
    viewer.seeds = Point[(0.25,0.25)]
    frame!()
    scroll_controls(-20f0)
    click_widget("direction")
    @assert viewer.direction == 2
    path = only(viewer.cache.orbit.value)
    @assert last(path) == only(viewer.seeds)
    @assert isapprox(first(path)[2], 0.25exp(1); rtol=1e-6)
    r = widget_rect(ui, widget_id("direction"))
    input.mouse_x = r.x + r.w * 0.85f0
    input.mouse_y = r.y + r.h/2
    input.mouse_clicked = true
    frame!()
    input.mouse_clicked = false
    bare = frame!()
    @assert viewer.direction == 3 && length(viewer.cache.orbit.value) == 2
    saved_paths = viewer.cache.orbit.value
    click_widget("arrow_placement", 0.85f0)
    @assert viewer.arrow_placement == 3 && frame!() != bare
    click_widget("arrow_placement")
    @assert viewer.arrow_placement == 2 && viewer.cache.orbit.value === saved_paths
    click_widget("arrow_placement", 0.15f0)
    @assert viewer.arrow_placement == 1
    click_widget("stable")
    stable = frame!()
    @assert viewer.stable && !viewer.unstable && stable != bare
    paths = viewer.cache.manifolds.value
    @assert length(paths.stable) == length(paths.unstable) == 2
    click_widget("unstable")
    @assert viewer.unstable && frame!() != stable
    @assert paths === viewer.cache.manifolds.value
    click_widget("clear")
    @assert isempty(viewer.seeds) && paths === viewer.cache.manifolds.value
    choose_view(0.375f0)
    @assert ed.direction == 1
    println("Backward and two-sided trajectories and saddle manifold controls passed")
    mktempdir() do dir
        viewer.style = 2
        ed.model = Bifurcation(BIFURCATIONS[7].rhs)
        ed.show_slice = false
        refresh_diagram!(ed)
        frame!()
        @assert ed.model.sweep == 1 && text_buffer_string(ed.fixed[2]) == "0.05"
        @assert length(critical_points!(ed.model)) == 2
        ed.fixed[2] = TextBuffer("0.5")
        frame!()
        @assert isempty(critical_points!(ed.model))
        @assert tikz_label("λ_1") == raw"\ensuremath{\lambda}\_1"
        @assert tikz_label("Αβ") == raw"A\ensuremath{\beta}"
        for screen in (3,4,1,2), format in 1:4
            viewer.screen = screen
            viewer.export_format = format
            name = save_figure(viewer, dir)
            file = joinpath(dir,name)
            @assert filesize(file) > 1000
            if format == 4
                tex = read(file, String)
                @assert endswith(name, ".tex") && occursin(raw"\begin{tikzpicture}", tex)
                @assert occursin(raw"\path[", tex) && occursin(raw"\end{document}", tex)
                continue
            end
            header = read(file)[1:4]
            @assert header == (codeunits("<?xm"), UInt8[137,80,78,71], codeunits("%PDF"))[format]
        end
        @assert save_figure(viewer, dir) == "bifurcation-diagram-2.tex"
    end
    # The list scrolls independently in a short window, with Back pinned.
    viewer.examples_open = true
    frame!(330f0)
    frame!(330f0)
    last_row() = widget_rect(ui, widget_id("example_$(length(DIAGRAM_OPTIONS))"))
    back = widget_rect(ui, widget_id("close_examples"))
    @assert last_row().y > 330
    input.mouse_x, input.mouse_y = 160f0, 180f0
    input.wheel_y = -20f0
    frame!(330f0)
    input.wheel_y = 0f0
    frame!(330f0)
    @assert back == widget_rect(ui, widget_id("close_examples"))
    @assert back.y + back.h < last_row().y < 330 - last_row().h
    input.mouse_y = last_row().y + last_row().h/2
    input.mouse_clicked = true
    frame!(330f0)
    @assert !viewer.examples_open && ed.selected == length(DIAGRAM_OPTIONS)
    println("Strata CPU rendering, selection, visibility and bounds passed")
    return initial
end

pixels = smoke()
