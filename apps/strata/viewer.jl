using Strata
using PhasePortraitApp
include("../orbits.jl")
include("../presentation.jl")
include("../navigation.jl")

const APP_VERSION = "v$(pkgversion(PhasePortraitApp))"
const VIEW_TITLES = ("Planar system  $APP_VERSION    /    Click to start or drag an orbit",
                     "Bifurcation  $APP_VERSION    /    Click to start or drag an orbit",
                     "Phase line  $APP_VERSION    /    x' = f(x)",
                     "Non-autonomous  $APP_VERSION    /    Click to start or drag an orbit")
const TAB_LINES = (("Planar","system"), ("Bifurcation",), ("Phase line",), ("Non-","autonomous"))
const TAB_SLOTS = fill("", length(TAB_LINES))
const CANVAS = widget_id("portrait")
const COLORS = (rgba(101,134,154), rgba(54,211,177), rgba(252,167,85))
const ORBIT_COLORS = (rgba(159,164,255), rgba(189,222,96), rgba(215,147,255),
                      rgba(90,195,255), rgba(247,222,148))

include("bifurcation.jl")
include("scalar.jl")

Base.@kwdef mutable struct OrbitDrag
    index::Int = 0
    origin::Point = (0.,0.)
    moving::Bool = false
    touch_scale::Float32 = 1f0
end

Base.@kwdef mutable struct Viewer
    drag::OrbitDrag = OrbitDrag()
    grab_only::Bool = false
    screen::Int32 = 1
    examples_open::Bool = false
    style::Int32 = 1
    inspected::Point = (NaN,NaN)
    arrow_placement::Int32 = 0
    show_starts::Bool = true
    arrow_count::Int = 3
    arrow_size::Int = 12
    diagram::DiagramEditor = DiagramEditor()
    line::ScalarEditor = ScalarEditor(timed=false)
    timeplot::ScalarEditor = ScalarEditor(timed=true)
    cache::Cache = Cache()
    system::PlanarSystem = PlanarSystem(first(EXAMPLES).rhs)
    settings::Vector{Parameter} = copy(first(EXAMPLES).params)
    ranges::Vector{TextBuffer} = range_buffers(settings)
    equations::NTuple{2,TextBuffer} = equation_buffers(system)
    selection::Int32 = 2
    editing::Int = 0
    edit_error::String = ""
    final_time::Float64 = Portrait().final_time
    time_input::TextBuffer = TextBuffer(string(final_time))
    inputs::Vector{TextBuffer} = TextBuffer.(["-3", "3", "-4", "4"])
    density::Int = Portrait().density
    mode::Int32 = 1
    direction::Int32 = 1
    stable::Bool = false
    unstable::Bool = false
    manifold_status::String = ""
    bounds::NTuple{4,Float64} = Portrait().bounds
    seeds::Path = [Portrait().seed]
    trajectory::Bool = true
    field::Bool = true
    nullclines::Bool = true
    equal::Bool = true
    failed::Bool = false
    export_format::Int = 0
    export_message::String = ""
end

plot_bounds(v) = v.screen == 1 ? v.bounds : v.screen == 2 ? diagram_bounds(v.diagram.model) :
                 scalar_editor(v).bounds
equal_units(v) = v.screen == 1 && v.equal

function navigate!(v, kx, ky, dx, dy)
    limits = viewbounds(plot_bounds(v), kx, ky, dx, dy)
    isnothing(limits) && return
    if v.screen == 1
        v.bounds = limits
        v.inputs = bound_buffers(limits)
    elseif v.screen >= 3
        ed = scalar_editor(v)
        ed.bounds = limits
        ed.inputs = bound_buffers(limits)
    else
        model = v.diagram.model
        set_diagram!(model, limits, [p.value for p in model.settings])
        v.diagram.inputs = bound_buffers(limits)
    end
    return nothing
end

const MODES = ["Single trajectory", "Multiple trajectories"]
const FIXED_COLOR = rgba(252, 90, 134)

function stepper!(ui, key, buffer, input!)
    input!(ui, widget_id(key), buffer; width=94f0, height=36f0)
    begin_vstack!(ui; width=24f0, gap=0f0)
    for (delta, icon) in ((1, ICON_CHEVRON_UP), (-1, ICON_CHEVRON_DOWN))
        if ui_button!(ui, widget_id("$key:$delta"), ""; icon, variant=VARIANT_SECONDARY,
                      min_w=24f0, fixed_w=24f0, height=18f0)
            value = tryparse(Float64, text_buffer_string(buffer))
            if !isnothing(value) && isfinite(value)
                buffer = TextBuffer(string(value + delta))
            end
        end
    end
    end_container!(ui)
    return buffer
end

const OPTIONS = ["Custom system", [e.name for e in EXAMPLES]...]
const RHS_IDS = (widget_id("rhsx"), widget_id("rhsy"))

equation_buffers(system) = map(s -> TextBuffer(s; capacity=1024), system.rhs)
range_buffers(settings) = TextBuffer[TextBuffer(string(x)) for p in settings for x in (p.lo, p.hi)]

function load_example!(v, example)
    v.system = PlanarSystem(example.rhs)
    v.settings = copy(example.params)
    v.ranges = range_buffers(v.settings)
    v.equations = equation_buffers(v.system)
    v.edit_error = ""
    v.editing = 0
end

function apply_equations!(v)
    rhs = map(text_buffer_string, v.equations)
    if rhs == v.system.rhs
        v.edit_error = ""
        return
    end
    try
        v.system = PlanarSystem(rhs)
    catch err
        err isa ArgumentError || rethrow()
        v.edit_error = err.msg::String
        return
    end
    v.selection = 1
    v.settings = parameter_settings(v.system, v.settings)
    v.ranges = range_buffers(v.settings)
    v.edit_error = ""
end

function editor!(ui, v, input!)
    for (i, axis) in enumerate(("x", "y"))
        begin_hstack!(ui; height=32f0, gap=4f0)
        ui_label!(ui, "$axis' =")
        input!(ui, RHS_IDS[i], v.equations[i]; width=234f0, height=32f0)
        end_container!(ui)
    end
    apply = ui_button!(ui, widget_id("apply"), "Apply equations"; height=30f0)
    focused = something(findfirst(==(ui.focus.focused_id), RHS_IDS), 0)
    if apply || (v.editing != 0 && v.editing != focused) ||
       (focused != 0 && ui.input.last_key in (Strata.KEY_RETURN, Strata.KEY_TAB))
        apply_equations!(v)
    end
    v.editing = focused
    isempty(v.edit_error) || ui_label!(ui, v.edit_error; color=COLORS[3])
end

function limits_row!(ui, inputs, i, name, key, input!::F) where {F}
    ui_label!(ui, "$name min                         $name max"; size_px=14f0)
    begin_hstack!(ui; height=36f0, gap=4f0)
    for j in i:i+1
        inputs[j] = stepper!(ui, "$key$j", inputs[j], input!)
    end
    end_container!(ui)
end

# Give the list its own scroll region. Strata's dropdown popup extends outside
# the controls canvas on short screens and does not scroll the options.
example_options(v) = v.screen == 1 ? OPTIONS : v.screen == 2 ? DIAGRAM_OPTIONS :
                     v.screen == 3 ? LINE_OPTIONS : TIME_OPTIONS
example_selection(v) = v.screen == 1 ? v.selection : v.screen == 2 ? v.diagram.selected :
                       scalar_editor(v).selection

function example_list!(ui, v)
    planar = v.screen == 1
    options = example_options(v)
    current = example_selection(v)
    if ui_button!(ui, widget_id("close_examples"), "Back to controls";
                  icon=ICON_CHEVRON_LEFT, variant=VARIANT_SECONDARY, height=36f0) ||
       ui.input.last_key == Strata.KEY_ESCAPE
        v.examples_open = false
    end
    list_id = widget_id("example_list$(v.screen)")
    begin_scroll!(ui, list_id; gap=4f0, padding=Edges(4f0))
    for (i, name) in enumerate(options)
        variant = i == current ? VARIANT_PRIMARY : VARIANT_SECONDARY
        if ui_button!(ui, widget_id("example_$i"), name; height=44f0, variant, text_align=TEXT_START)
            v.examples_open = false
            i == current && continue
            if planar
                v.selection = Int32(i)
                i > 1 && load_example!(v, EXAMPLES[i-1])
            elseif v.screen >= 3
                ed = scalar_editor(v)
                ed.selection = Int32(i)
                if i > 1
                    rhs = (ed.timed ? TIME_EQUATIONS : PHASE_LINES)[i-1].rhs
                    ed.equation = TextBuffer(rhs; capacity=1024)
                    edit_scalar!(ed, rhs, i)
                end
            else
                ed = v.diagram
                ed.selected = Int32(i)
                if i > 1
                    ed.model = Bifurcation(BIFURCATIONS[i-1].rhs)
                    ed.equation = TextBuffer(ed.model.rhs; capacity=1024)
                    refresh_diagram!(ed)
                end
            end
        end
    end
    end_scroll!(ui)
end

# Strata's segmented control handles selection and keyboard navigation, but
# its built-in text renderer only supports a single line per segment.
function draw_tab_labels!(list, ui, screen)
    bar = widget_rect(ui, widget_id("view_mode"))
    width = bar.w / Float32(length(TAB_LINES))
    for (i, lines) in enumerate(TAB_LINES)
        center = bar.x + (i - 0.5f0)*width
        color = i == screen ? rgba(255,255,255) : ui.theme.text
        top = bar.y + (bar.h - 13f0*length(lines))/2
        for (j, text) in enumerate(lines)
            w = measure_text_width(ui.atlas, text, 12f0)
            scale = min(1f0, (width - 8f0)/w)
            draw_sdf_text!(list, ui.atlas, center - scale*w/2, top + (j-1)*13f0,
                           text, 12f0*scale, color)
        end
    end
end

function controls!(ui, v, input!::F = ui_text_input!; height=0f0, footer! = nothing) where {F}
    begin_vstack!(ui; width=344f0, height, gap=4f0, padding=Edges(10f0))
    push_style!(ui; font_sm=13f0)
    previous_screen = v.screen
    v.screen = ui_segmented!(ui, widget_id("view_mode"), TAB_SLOTS, v.screen;
                             height=ui.theme.panel_header_h - 4f0)
    v.style = ui_segmented!(ui, widget_id("plot_style"), PLOT_STYLES, v.style; height=30f0)
    pop_style!(ui)
    previous_screen == v.screen || (v.examples_open = false)
    if v.examples_open
        example_list!(ui, v)
        end_container!(ui)
        return
    end
    begin_scroll!(ui, scroll_id(v); gap=5f0, padding=Edges(4f0))
    id = v.screen == 1 ? widget_id("examples") : widget_id("scalar_examples")
    name = example_options(v)[example_selection(v)]
    v.examples_open = ui_button!(ui, id, name; icon=ICON_CHEVRON_DOWN, height=36f0,
                                 variant=VARIANT_SECONDARY, text_align=TEXT_START)
    if v.screen == 1
        portrait_controls!(ui, v, input!)
    elseif v.screen >= 3
        scalar_controls!(ui, v, input!)
    else
        diagram_controls!(ui, v.diagram, input!, v.style)
        cursor_label!(ui, v)
        ed = v.diagram
        if ed.mode == 2
            name = ed.model.settings[ed.model.sweep].name
            label = ed.hold_parameter && !isempty(ed.seeds) ?
                "Hold $name = " * string(round(last(ed.seeds)[1]; sigdigits=6)) : "Hold parameter"
            ed.hold_parameter = ui_toggle!(ui, widget_id("hold_parameter"), label, ed.hold_parameter)
        else
            ed.hold_parameter = false
        end
    end
    v.screen == 3 || arrow_controls!(ui, v)
    begin_hstack!(ui; height=32f0, gap=5f0)
    ui_label!(ui, "Export")
    for (i, format) in enumerate(("SVG", "PNG", "PDF", "TikZ"))
        if ui_button!(ui, widget_id("export" * format), format; height=30f0, min_w=54f0, fixed_w=54f0)
            v.export_format = i
        end
    end
    end_container!(ui)
    isempty(v.export_message) || ui_label!(ui, v.export_message; size_px=13f0)
    isnothing(footer!) || footer!(ui)
    end_scroll!(ui)
    end_container!(ui)
end

function arrow_controls!(ui, v)
    v.show_starts = ui_toggle!(ui, widget_id("show_starts"), "Show starting points", v.show_starts)
    ui_label!(ui, "Arrow placement")
    placement = Int32(arrow_placement(v.style, v.arrow_placement))
    selected = ui_segmented!(ui, widget_id("arrow_placement"), ARROW_PLACEMENTS, placement; height=32f0)
    selected == placement || (v.arrow_placement = selected)
    if selected == ARC_ARROWS
        v.arrow_count = round(Int, ui_slider!(ui, widget_id("arrow_count"), "Orbit arrows",
            Float32(v.arrow_count), 1f0, 6f0; width=260f0, is_int=true))
    end
    if v.style != 1
        v.arrow_size = round(Int, ui_slider!(ui, widget_id("arrow_size"), "Arrow size",
            Float32(v.arrow_size), 8f0, 18f0; width=260f0, is_int=true))
    end
end

scroll_id(v) = widget_id(("controls","diagram_controls","line_controls","time_controls")[v.screen])

function portrait_controls!(ui, v, input!::F) where {F}
    editor!(ui, v, input!)
    parameters_and_limits!(ui, v, input!, ("x","y"))
    layer_controls!(ui, v)
    duration_control!(ui, v, input!, "Final time")
end

function parameters_and_limits!(ui, v, input!::F, labels) where {F}
    for (i, p) in enumerate(v.settings)
        value = ui_slider!(ui, widget_id("parameter$i"), p.name, Float32(p.value),
                           Float32(p.lo), Float32(p.hi); width=260f0)
        limits_row!(ui, v.ranges, 2i-1, p.name, "parameter_limit", input!)
        span = parse_limits(text_buffer_string(v.ranges[2i-1]), text_buffer_string(v.ranges[2i]))
        if isnothing(span) || !(0 < Float32(span[2]) - Float32(span[1]) < Inf)
            ui_label!(ui, "Use finite, increasing limits."; color=COLORS[3])
            span = (p.lo, p.hi)
        end
        current = value == Float32(p.value) ? p.value : Float64(value)
        v.settings[i] = Parameter(p.name, clamp(current, span...), span...)
    end
    limits_row!(ui, v.inputs, 1, labels[1], "limit", input!)
    limits_row!(ui, v.inputs, 3, labels[2], "limit", input!)
    limits = parsebounds(map(text_buffer_string, v.inputs))
    if isnothing(limits)
        ui_label!(ui, "Use finite, increasing limits."; color=COLORS[3])
    else
        v.bounds = limits
    end
end

function duration_control!(ui, v, input!::F, label) where {F}
    begin_hstack!(ui; height=36f0, gap=4f0)
    ui_label!(ui, label)
    v.time_input = stepper!(ui, "final_time", v.time_input, input!)
    end_container!(ui)
    requested_time = parse_final_time(text_buffer_string(v.time_input))
    if isnothing(requested_time)
        ui_label!(ui, "Use a finite, positive time."; color=COLORS[3])
    else
        v.final_time = requested_time
    end
    if v.failed && v.trajectory
        ui_label!(ui, "A trajectory direction failed."; color=COLORS[3])
    elseif v.trajectory && !isempty(v.cache.truncated)
        ui_label!(ui, "Showing partial orbit (solver stopped)."; color=COLORS[3], size_px=14f0)
    end
end

function density_control!(ui, v)
    v.density = round(Int, ui_slider!(ui, widget_id("density"), "Grid density",
        Float32(v.density), Float32(first(DENSITIES)), Float32(last(DENSITIES));
        width=260f0, is_int=true))
end

function layer_controls!(ui, v)
    density_control!(ui, v)
    v.equal = ui_toggle!(ui, widget_id("units"), "Equal x and y units", v.equal)
    v.trajectory = ui_toggle!(ui, widget_id("orbit"), "Trajectory", v.trajectory)
    v.field = ui_toggle!(ui, widget_id("field"), "Direction field", v.field)
    v.nullclines = ui_toggle!(ui, widget_id("zeros"), "Nullclines", v.nullclines)
    if v.style != 1
        ui_label!(ui, "Long dashes: x' = 0    Short: y' = 0"; size_px=15f0)
        ui_label!(ui, "Tap an equilibrium to inspect it."; size_px=15f0)
        ui_label!(ui, "Filled: sink    Open: source"; size_px=15f0)
        ui_label!(ui, "Half: saddle    Diamond: unresolved"; size_px=15f0)
    else
        begin_hstack!(ui; height=21f0)
        ui_label!(ui, "x' = 0"; color=COLORS[2])
        ui_label!(ui, "y' = 0"; color=COLORS[3])
        ui_label!(ui, "Fixed point"; color=FIXED_COLOR)
        end_container!(ui)
    end
    orbit_controls!(ui, v)
    ui_label!(ui, "Saddle manifolds")
    v.stable = ui_toggle!(ui, widget_id("stable"), "Stable (solid)", v.stable)
    v.unstable = ui_toggle!(ui, widget_id("unstable"), "Unstable (dashed)", v.unstable)
    if (v.stable || v.unstable) && !isempty(v.manifold_status)
        ui_label!(ui, v.manifold_status; size_px=14f0)
    end
    cursor_label!(ui, v)
end

function orbit_controls!(ui, v)
    v.mode = ui_radio_group!(ui, widget_id("mode"), MODES, v.mode)
    if v.mode == 1 && length(v.seeds) > 1
        v.seeds = [last(v.seeds)]
    end
    if ui_button!(ui, widget_id("clear"), "Clear orbits"; height=32f0, variant=VARIANT_SECONDARY)
        empty!(v.seeds)
    end
    ui_label!(ui, "Integration direction")
    push_style!(ui; font_sm=13f0)
    v.direction = ui_segmented!(ui, widget_id("direction"), TIME_DIRECTIONS, v.direction; height=32f0)
    pop_style!(ui)
    start = isempty(v.seeds) ? "—" : string(round.(last(v.seeds); sigdigits=4))
    ui_label!(ui, "Start: $start")
end

function cursor_label!(ui, v)
    point = cursor_point(viewport(widget_rect(ui, CANVAS), v), plot_bounds(v), ui.input)
    readout = isnothing(point) ? "( , )" : string(round.(point; sigdigits=4))
    ui_label!(ui, "Cursor: $readout")
end

function viewport(r, v)
    a,b,c,d = v.bounds
    width, height = r.w - 86, r.h - 64
    if equal_units(v)
        ratio = (b-a) / (d-c)
        if ratio > width / height
            height = width / ratio
        else
            width = height * ratio
        end
    end
    return Rect(Float32(r.x+(r.w-width)/2+12), Float32(r.y+(r.h-height)/2-6),
                Float32(width), Float32(height))
end

function cursor_point(box, bounds, input)
    box.w > 0 && box.h > 0 || return nothing
    u = (input.mouse_x - box.x) / box.w
    v = (input.mouse_y - box.y) / box.h
    0 <= u <= 1 && 0 <= v <= 1 || return nothing
    a, b, c, d = bounds
    point = (a + u*(b-a), d - v*(d-c))
    return validseed(point) ? point : nothing
end

function draw_path!(list, path, bounds, px, py, color, width; dashed=false, dash_length=8f0)
    # Carry the dash start across contour vertices in screen pixels.
    dash_start = 0f0
    gap = 6f0
    stroke = Stroke(color, width)
    for i in 2:length(path)
        segment = clip_segment(path[i-1]..., path[i]..., bounds)
        isnothing(segment) && continue
        x, y, u, w = segment
        x0, y0, x1, y1 = px(x), py(y), px(u), py(w)
        if !dashed
            draw!(list, Line(x0, y0, x1, y1), stroke)
            continue
        end
        dx, dy = x1 - x0, y1 - y0
        distance = hypot(dx, dy)
        isfinite(distance) && distance > 0 || continue
        while dash_start < distance
            t0 = max(0f0, dash_start) / distance
            t1 = min(distance, dash_start + dash_length) / distance
            draw!(list, Line(x0 + t0*dx, y0 + t0*dy, x0 + t1*dx, y0 + t1*dy), stroke)
            dash_start + dash_length > distance && break
            dash_start += dash_length + gap
        end
        dash_start -= distance
    end
end

function draw_direction!(list, from, to, px, py, color, size)
    x, y = px(to[1]), py(to[2])
    dx, dy = x - px(from[1]), y - py(from[2])
    distance = hypot(dx, dy)
    isfinite(distance) && distance > 0 || return
    u, v = dx/distance, dy/distance
    base_x, base_y = x - size*u, y - size*v
    radius = size * (5f0/12f0)
    head = Triangle(Vec2(x,y), Vec2(base_x - radius*v, base_y + radius*u),
                    Vec2(base_x + radius*v, base_y - radius*u))
    draw!(list, head, Fill(color))
end

# A press on a visible orbit reserves its slot. A click without motion
# leaves even an interior point on a long trajectory unchanged.
function grab_orbit!(v, ed, box, bounds, input, point)
    ed.trajectory && !isempty(ed.seeds) || return false
    # Only a one-finger drag gets a larger target. Taps still place close starts.
    radius = v.grab_only ? 18.0 * v.drag.touch_scale : 7.0
    if ed isa DiagramEditor
        series = indexed_diagram_orbits(ed.model.orbits.value)
        index = nearest_orbit(series, ed.seeds, v.show_starts, bounds, box.w, box.h, point, radius)
    else
        all(seed -> haskey(ed.cache.solutions, seed), ed.seeds) || return false
        paths = indexed_orbits(ed.cache, ed.seeds)
        index = nearest_orbit(paths, ed.seeds, v.show_starts, bounds, box.w, box.h, point, radius)
    end
    index == 0 && return false
    if input.mouse_down
        v.drag.index = index
        v.drag.origin = (input.mouse_x, input.mouse_y)
        v.drag.moving = false
    end
    return true
end

function select_seed!(v, ed, box, bounds, input, interactive)
    interactive || return
    drag = v.drag
    if input.mouse_clicked || v.grab_only
        point = cursor_point(box, bounds, input)
        isnothing(point) && return
        grab_orbit!(v, ed, box, bounds, input, point) && return
        v.grab_only && return
        if ed isa DiagramEditor && ed.mode == 2 && ed.hold_parameter && !isempty(ed.seeds)
            point = (last(ed.seeds)[1], point[2])
        end
        ed.mode == 1 && empty!(ed.seeds)
        push!(ed.seeds, point)
    elseif drag.index in eachindex(ed.seeds)
        drag.moving |= hypot(input.mouse_x-drag.origin[1], input.mouse_y-drag.origin[2]) > 2
        drag.moving || return
        point = cursor_point(box, bounds, input)
        isnothing(point) && return
        if ed isa DiagramEditor && ed.mode == 2 && ed.hold_parameter
            point = (ed.seeds[drag.index][1], point[2])
        end
        ed.seeds[drag.index] = point
    end
end

function draw_orbits!(list, series, seeds, bounds, px, py, v)
    a, b, c, d = bounds
    placement = arrow_placement(v.style, v.arrow_placement)
    for (path, color) in series
        stroke = v.style == 1 ? color : rgba(plot_colors(v.style).curve...)
        draw_path!(list, path, bounds, px, py, stroke, 2.5f0)
        for (from, to) in arrow_steps(path, bounds, v.arrow_count, placement)
            draw_direction!(list, from, to, px, py, stroke, v.style == 1 ? 12f0 : Float32(v.arrow_size))
        end
    end
    v.show_starts || return
    for (i, (x,y)) in enumerate(seeds)
        a <= x <= b && c <= y <= d || continue
        dot = Circle(px(x), py(y), 5f0)
        color = v.style == 1 ? ORBIT_COLORS[mod1(i, length(ORBIT_COLORS))] : rgba(plot_colors(v.style).curve...)
        draw!(list, dot, Fill(color))
        draw!(list, dot, Stroke(rgba(255,255,255), 1.5f0))
    end
end

function draw_manifolds!(list, v, p, px::F, py::G) where {F,G}
    m = manifolds!(v.cache, p)
    v.manifold_status = manifold_message(m)
    colors = manifold_colors(v.style, v.style == 1)
    for (i, paths) in enumerate((m.stable, m.unstable))
        (i == 1 ? v.stable : v.unstable) || continue
        color = rgba(colors[i]...)
        for path in paths
            draw_path!(list, path, p.bounds, px, py, color, 2.6f0; dashed=i == 2)
            for (from, to) in arrow_steps(path, p.bounds, v.style == 1 ? 2 : v.arrow_count)
                draw_direction!(list, from, to, px, py, color, v.style == 1 ? 12f0 : Float32(v.arrow_size))
            end
        end
    end
end

function equilibrium_marker!(list, x, y, kind, palette, box)
    ink = rgba(palette.ink...)
    if kind == :uncertain
        color = Fill(rgba(palette.accent...))
        a,b = Vec2(x-6f0,y), Vec2(x+6f0,y)
        draw!(list, Triangle(a,Vec2(x,y-6f0),b), color)
        draw!(list, Triangle(a,b,Vec2(x,y+6f0)), color)
        return
    end
    dot = Circle(x,y,6f0)
    draw!(list, dot, Fill(kind == :stable ? ink : rgba(palette.paper...)))
    if kind == :saddle
        set_clip!(list, box.x,box.y,x-box.x,box.h)
        draw!(list, dot, Fill(ink))
        set_clip!(list, box.x,box.y,box.w,box.h)
    end
    draw!(list, dot, Stroke(ink,2f0))
end

function draw_branches!(list, ed, bounds, px, py, palette, box)
    diagram = diagram!(ed.model)
    paths = branches!(ed.model)
    for (i, group) in enumerate((paths.stable, paths.unstable)), path in group
        draw_path!(list, path, bounds, px, py, rgba(palette.curve...), 2.7f0; dashed=i==2)
    end
    for (p,x) in diagram.inconclusive
        equilibrium_marker!(list, px(p), py(x), :uncertain, palette, box)
    end
    ed.show_slice || return
    p = slice_position(ed.model, ed.fraction)
    roots = diagram_slice!(ed.model, p)
    draw_path!(list, [(p,bounds[3]),(p,bounds[4])], bounds, px, py,
               rgba(palette.ink...), 1f0; dashed=true, dash_length=3f0)
    for (points, kind) in ((roots.stable,:stable), (roots.unstable,:unstable), (roots.inconclusive,:uncertain))
        for (_,x) in points
            equilibrium_marker!(list, px(p), py(x), kind, palette, box)
        end
    end
end

function inspect!(list, eq, box, px, py, atlas)
    x,y = eq.point
    left = clamp(px(x)-120f0, box.x, max(box.x,box.x+box.w-295f0))
    top = py(y)-box.y > 84f0 ? py(y)-83f0 : py(y)+12f0
    draw!(list, Rect(left,top,295f0,70f0), Fill(rgba(29,44,58)))
    labels = (stability_label(eq.kind), string(round.(eq.point; sigdigits=4)), spectrum_label(eq))
    for (i, label) in enumerate(labels)
        draw_sdf_text!(list, atlas, left+9f0, top+7f0+(i-1)*20f0, label, 14f0, rgba(255,255,255))
    end
end

# Mark the limiting parameter of the compactified example, never a spurious
# finite intersection at the origin.
function infinity_guide!(list, model, bounds, px, py, ink, atlas)
    p = infinity_parameter(model)
    isnothing(p) && return
    a,b,c,d = bounds
    a <= p <= b || return
    draw_path!(list, [(p,c),(p,d)], bounds, px, py, ink, 1.5f0; dashed=true)
    left = min(px(p)+8f0, px(b)-152f0)
    draw_sdf_text!(list, atlas, left, py(d)+8f0, "From infinity at λ = 0", 14f0, ink)
end

function critical_markers!(list, ed, box, px, py, palette, classic, input, interactive, atlas)
    events = critical_points!(ed.model)
    clicked = interactive && input.mouse_clicked
    clicked && (ed.inspected = (NaN,NaN))
    hit = false
    ink = classic ? BRANCH_COLORS[3] : rgba(palette.ink...)
    for event in events
        p,x = event.point
        u,v = px(p),py(x)
        left = u+35f0 > box.x+box.w ? u-32f0 : u+9f0
        top = v-23f0 < box.y ? v+7f0 : v-23f0
        if clicked && (hypot(u-input.mouse_x,v-input.mouse_y) <= 10 ||
                       (left <= input.mouse_x <= left+24 && top <= input.mouse_y <= top+18))
            hit = true
            ed.inspected = event.point
        end
        if classic
            draw!(list, Circle(u,v,6f0), Fill(ink))
        else
            equilibrium_marker!(list, u, v, semistable(event) ? :saddle : :uncertain, palette, box)
        end
        draw_sdf_text!(list, atlas, left, top, critical_code(event.kind), 15f0, ink)
    end
    if list isa DrawList
        for event in events
            event.point == ed.inspected || continue
            draw!(list, Rect(box.x,box.y,box.w,30f0), Fill(rgba(29,44,58)))
            draw_sdf_text!(list, atlas, box.x+8f0, box.y+6f0, critical_label(event),
                           15f0, rgba(255,255,255))
        end
    end
    return hit
end

function portrait!(list, v, box, input, interactive, atlas)
    a,b,c,d = plot_bounds(v)
    box.w > 0 && box.h > 0 || return
    px(x) = Float32(box.x + (x-a)/(b-a) * box.w)
    py(y) = Float32(box.y + (d-y)/(d-c) * box.h)
    classic = v.style == 1
    palette = plot_colors(v.style)
    field_color = classic ? COLORS[1] : rgba(palette.field...)
    draw!(list, box, Fill(classic ? rgba(16,30,48) : rgba(palette.paper...)))
    ink = list isa DrawList || classic ? rgba(180,198,218) : rgba(palette.ink...)
    grid = Stroke(classic ? rgba(44,64,85) : rgba(221,225,224), 1f0)
    label(x,y,t) = draw_sdf_text!(list, atlas, x, y, t, 14f0, ink)
    for x in range(a,b; length=5)
        draw!(list, Line(px(x),py(c),px(x),py(d)), grid)
        label(px(x)-12, py(c)+8, string(round(x; sigdigits=4)))
    end
    for y in range(c,d; length=5)
        draw!(list, Line(px(a),py(y),px(b),py(y)), grid)
        label(px(a)-50, py(y)-5, string(round(y; sigdigits=4)))
    end
    model = v.diagram.model
    xlabel = v.screen == 2 ? model.settings[model.sweep].name : v.screen == 4 ? "t" : "x"
    if v.screen == 2 && length(xlabel) > 1
        label(px(a)+40, py(d)-24, "Parameter " * xlabel)
    else
        label(px(b)+12, py(c)-5, xlabel)
    end
    label(px(a)-4, py(d)-19, ("y","x","f(x)","x")[v.screen])
    set_clip!(list, box.x,box.y,box.w,box.h)
    if v.screen >= 3
        scalar_plot!(list, v, box, px, py, input, interactive, palette, field_color)
        return
    end
    if v.screen == 2
        ed = v.diagram
        bounds = diagram_bounds(model)
        infinity_guide!(list, model, bounds, px, py, classic ? BRANCH_COLORS[3] : rgba(palette.ink...), atlas)
        if ed.field
            for path in diagram_field!(model, ed.density)
                draw_path!(list, path, bounds, px, py, field_color, 1f0)
            end
        end
        if classic
            samples = diagram!(model)
            for (i, points) in enumerate((samples.stable, samples.unstable, samples.inconclusive))
                for (p, x) in points
                    draw!(list, Circle(px(p), py(x), i == 3 ? 4f0 : 1.8f0), Fill(BRANCH_COLORS[i]))
                end
            end
        else
            draw_branches!(list, ed, bounds, px, py, palette, box)
        end
        hit = critical_markers!(list, ed, box, px, py, palette, classic, input, interactive, atlas)
        hit || select_seed!(v, ed, box, bounds, input, interactive)
        if ed.trajectory
            orbits = diagram_orbits!(model, ed.seeds, DIRECTIONS[ed.direction])
            draw_orbits!(list, diagram_series(orbits, ORBIT_COLORS), ed.seeds, bounds, px, py, v)
        end
        return
    end
    system = with_parameters(v.system, [param.value for param in v.settings])
    p = Portrait(; system, direction=DIRECTIONS[v.direction], final_time=v.final_time, bounds=v.bounds, density=v.density,
                 trajectory=v.trajectory, field=v.field, nullclines=v.nullclines, equal=v.equal)
    inspected = false
    if !classic && interactive && input.mouse_clicked
        v.inspected = (NaN,NaN)
        distance = 10f0
        for eq in equilibria!(v.cache, p)
            x,y = eq.point
            a <= x <= b && c <= y <= d || continue
            gap = hypot(px(x)-input.mouse_x, py(y)-input.mouse_y)
            if gap < distance
                inspected, distance, v.inspected = true, gap, eq.point
            end
        end
    end
    inspected || select_seed!(v, v, box, v.bounds, input, interactive)
    layers = layers!(v.cache, p, v.seeds)
    v.failed = trajectory_failed(p, layers, length(v.seeds))
    for path in layers.field
        draw_path!(list, path, v.bounds, px, py, field_color, 1f0)
    end
    dx_color = classic ? COLORS[2] : rgba(palette.dx...)
    dy_color = classic ? COLORS[3] : rgba(palette.dy...)
    for (paths, color) in ((layers.dx, dx_color), (layers.dy, dy_color))
        for path in paths
            draw_path!(list, path, v.bounds, px, py, color, 2f0; dashed=true,
                       dash_length=!classic && paths === layers.dy ? 3f0 : 8f0)
        end
    end
    (v.stable || v.unstable) && draw_manifolds!(list, v, p, px, py)
    if v.trajectory
        placement = arrow_placement(v.style, v.arrow_placement)
        series = visible_orbits(v.cache, v.seeds, ORBIT_COLORS, placement)
        draw_orbits!(list, series, v.seeds, v.bounds, px, py, v)
    end
    if !classic
        info = equilibria!(v.cache, p)
        for eq in info
            x,y = eq.point
            a <= x <= b && c <= y <= d || continue
            equilibrium_marker!(list, px(x), py(y), marker_kind(eq.kind), palette, box)
        end
        for eq in info
            x, y = eq.point
            if list isa DrawList && eq.point == v.inspected && a <= x <= b && c <= y <= d
                inspect!(list, eq, box, px, py, atlas)
            end
        end
        return
    end
    for (x,y) in fixedpoints(p, v.cache)
        a <= x <= b && c <= y <= d || continue
        dot = Circle(px(x), py(y), 6f0)
        draw!(list, dot, Fill(FIXED_COLOR))
        draw!(list, dot, Stroke(rgba(255,255,255), 1.5f0))
    end
end

function render!(list, v, ui, width, height, metrics; panel! = controls!)
    reset!(list)
    begin_frame!(ui, Rect(0f0,0f0,width,height), 0.016f0)
    begin_hstack!(ui; padding=Edges(12f0), weight=1f0)
    panel!(ui, v)
    title = VIEW_TITLES[v.screen]
    begin_panel!(ui, title; weight=1f0)
    ui_canvas!(ui, CANVAS; width=200f0, height=200f0, weight=1f0)
    end_container!(ui)
    end_container!(ui)
    end_base!(ui, list)
    draw_tab_labels!(list, ui, v.screen)
    r, active = begin_canvas!(ui, list, CANVAS)
    if !active || ui.input.mouse_clicked || v.grab_only
        v.drag.index = 0
    end
    if r.w > 100 && r.h > 80
        portrait!(list, v, viewport(r,v), ui.input, active, ui.atlas)
    end
    ui.input.mouse_down || (v.drag.index = 0)
    v.grab_only = false
    end_canvas!(ui, list)
    end_overlays!(ui, list)
end

# Reuse the exact layer renderer without UI chrome, inspection popups or input.
function draw_figure!(list, v)
    paper = v.style == 1 ? rgba(16,30,48) : rgba(plot_colors(v.style).paper...)
    page = Rect(0f0,0f0,800f0,800f0)
    draw!(list, page, Fill(paper))
    portrait!(list, v, viewport(page,v), nothing, false, nothing)
end
