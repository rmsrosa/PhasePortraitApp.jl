using Strata
using PhasePortraitApp
include("../orbits.jl")
include("../navigation.jl")

const APP_VERSION = "v$(pkgversion(PhasePortraitApp))"
const PORTRAIT_TITLE = "Phase portrait  $APP_VERSION    /    Click to set the initial point"
const DIAGRAM_TITLE = "Bifurcation diagram  $APP_VERSION    /    Click to start an orbit"
const CANVAS = widget_id("portrait")
const COLORS = (rgba(101,134,154), rgba(54,211,177), rgba(252,167,85))
const ORBIT_COLORS = (rgba(159,164,255), rgba(189,222,96), rgba(215,147,255),
                      rgba(90,195,255), rgba(247,222,148))

include("bifurcation.jl")

Base.@kwdef mutable struct Viewer
    screen::Int32 = 1
    diagram::DiagramEditor = DiagramEditor()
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
    bounds::NTuple{4,Float64} = Portrait().bounds
    seeds::Path = [Portrait().seed]
    trajectory::Bool = true
    field::Bool = true
    nullclines::Bool = true
    equal::Bool = true
    failed::Bool = false
end

plot_bounds(v) = v.screen == 1 ? v.bounds : diagram_bounds(v.diagram.model)
equal_units(v) = v.screen == 1 && v.equal

function navigate!(v, kx, ky, dx, dy)
    limits = viewbounds(plot_bounds(v), kx, ky, dx, dy)
    isnothing(limits) && return
    if v.screen == 1
        v.bounds = limits
        v.inputs = bound_buffers(limits)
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
    selected = ui_dropdown!(ui, widget_id("examples"), v.selection, OPTIONS; width=272f0)
    if selected != v.selection
        v.selection = selected
        selected > 1 && load_example!(v, EXAMPLES[selected-1])
    end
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

function controls!(ui, v, input!::F = ui_text_input!; height=0f0) where {F}
    begin_vstack!(ui; width=344f0, height, gap=4f0, padding=Edges(10f0))
    push_style!(ui; font_sm=13f0)
    v.screen = ui_segmented!(ui, widget_id("view_mode"), VIEWS, v.screen;
                             height=ui.theme.panel_header_h - 4f0)
    pop_style!(ui)
    begin_scroll!(ui, scroll_id(v); gap=5f0, padding=Edges(4f0))
    if v.screen == 1
        portrait_controls!(ui, v, input!)
    else
        diagram_controls!(ui, v.diagram, input!)
        cursor_label!(ui, v)
    end
    end_scroll!(ui)
    end_container!(ui)
end

scroll_id(v) = v.screen == 1 ? widget_id("controls") : widget_id("diagram_controls")

function portrait_controls!(ui, v, input!::F) where {F}
    editor!(ui, v, input!)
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
    limits_row!(ui, v.inputs, 1, "x", "limit", input!)
    limits_row!(ui, v.inputs, 3, "y", "limit", input!)
    limits = parsebounds(map(text_buffer_string, v.inputs))
    if isnothing(limits)
        ui_label!(ui, "Use finite, increasing limits."; color=COLORS[3])
    else
        v.bounds = limits
    end
    layer_controls!(ui, v)
    begin_hstack!(ui; height=36f0, gap=4f0)
    ui_label!(ui, "Final time")
    v.time_input = stepper!(ui, "final_time", v.time_input, input!)
    end_container!(ui)
    requested_time = parse_final_time(text_buffer_string(v.time_input))
    if isnothing(requested_time)
        ui_label!(ui, "Use a finite, positive time."; color=COLORS[3])
    else
        v.final_time = requested_time
    end
    if v.failed && v.trajectory
        ui_label!(ui, "Trajectory unavailable."; color=COLORS[3])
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
    begin_hstack!(ui; height=21f0)
    ui_label!(ui, "x' = 0"; color=COLORS[2])
    ui_label!(ui, "y' = 0"; color=COLORS[3])
    ui_label!(ui, "Fixed point"; color=FIXED_COLOR)
    end_container!(ui)
    orbit_controls!(ui, v)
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

# Clip in data space before converting to Float32 screen coordinates.
function clip_segment(x, y, u, w, bounds)
    a, b, c, d = bounds
    for (lo, hi) in ((a,b), (c,d))
        min(x,u) > hi && return nothing
        max(x,u) < lo && return nothing
        if !(lo <= x <= hi)
            edge = clamp(x, lo, hi)
            y += (edge - x) / (u - x) * (w - y)
            x = edge
        end
        if !(lo <= u <= hi)
            edge = clamp(u, lo, hi)
            w += (edge - u) / (x - u) * (y - w)
            u = edge
        end
        x, y, u, w = y, x, w, u
    end
    return (x, y, u, w)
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

function draw_path!(list, path, bounds, px, py, color, width; dashed=false)
    # Carry the dash start across contour vertices in screen pixels.
    dash_start = 0f0
    dash_length, gap = 8f0, 6f0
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

function draw_direction!(list, from, to, px, py, color)
    x, y = px(to[1]), py(to[2])
    dx, dy = x - px(from[1]), y - py(from[2])
    distance = hypot(dx, dy)
    isfinite(distance) && distance > 0 || return
    u, v = dx/distance, dy/distance
    base_x, base_y = x - 12f0*u, y - 12f0*v
    head = Triangle(Vec2(x,y), Vec2(base_x - 5f0*v, base_y + 5f0*u),
                    Vec2(base_x + 5f0*v, base_y - 5f0*u))
    draw!(list, head, Fill(color))
end

function select_seed!(v, box, bounds, input, interactive)
    if interactive && input.mouse_clicked
        point = cursor_point(box, bounds, input)
        if !isnothing(point)
            v.mode == 1 && empty!(v.seeds)
            push!(v.seeds, point)
        end
    end
end

function draw_orbits!(list, series, seeds, bounds, px, py)
    a, b, c, d = bounds
    for (path, color) in series
        draw_path!(list, path, bounds, px, py, color, 2.5f0)
        for i in arrow_indices(path, bounds)
            draw_direction!(list, path[i-1], path[i], px, py, color)
        end
    end
    for (i, (x,y)) in enumerate(seeds)
        a <= x <= b && c <= y <= d || continue
        dot = Circle(px(x), py(y), 5f0)
        draw!(list, dot, Fill(ORBIT_COLORS[mod1(i, length(ORBIT_COLORS))]))
        draw!(list, dot, Stroke(rgba(255,255,255), 1.5f0))
    end
end

function portrait!(list, v, box, input, interactive, atlas)
    a,b,c,d = plot_bounds(v)
    box.w > 0 && box.h > 0 || return
    px(x) = Float32(box.x + (x-a)/(b-a) * box.w)
    py(y) = Float32(box.y + (d-y)/(d-c) * box.h)
    draw!(list, box, Fill(rgba(16,30,48)))
    ink = rgba(180,198,218)
    grid = Stroke(rgba(44,64,85), 1f0)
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
    xlabel = v.screen == 1 ? "x" : model.settings[model.sweep].name
    if v.screen == 2 && length(xlabel) > 1
        label(px(a)+40, py(d)-24, "Parameter " * xlabel)
    else
        label(px(b)+12, py(c)-5, xlabel)
    end
    label(px(a)-4, py(d)-19, v.screen == 1 ? "y" : "x")
    set_clip!(list, box.x,box.y,box.w,box.h)
    if v.screen == 2
        ed = v.diagram
        bounds = diagram_bounds(model)
        select_seed!(ed, box, bounds, input, interactive)
        if ed.field
            for path in diagram_field!(model, ed.density)
                draw_path!(list, path, bounds, px, py, COLORS[1], 1f0)
            end
        end
        samples = diagram!(model)
        for (i, points) in enumerate((samples.stable, samples.unstable, samples.inconclusive))
            for (p, x) in points
                draw!(list, Circle(px(p), py(x), i == 3 ? 4f0 : 1.8f0), Fill(BRANCH_COLORS[i]))
            end
        end
        if ed.trajectory
            orbits = diagram_orbits!(model, ed.seeds)
            draw_orbits!(list, diagram_series(orbits, ORBIT_COLORS), ed.seeds, bounds, px, py)
        end
        return
    end
    select_seed!(v, box, v.bounds, input, interactive)
    system = with_parameters(v.system, [param.value for param in v.settings])
    p = Portrait(; system, final_time=v.final_time, bounds=v.bounds, density=v.density,
                 trajectory=v.trajectory, field=v.field, nullclines=v.nullclines, equal=v.equal)
    layers = layers!(v.cache, p, v.seeds)
    v.failed = trajectory_failed(p, layers, length(v.seeds))
    for path in layers.field
        draw_path!(list, path, v.bounds, px, py, COLORS[1], 1f0)
    end
    for (paths, color) in ((layers.dx, COLORS[2]), (layers.dy, COLORS[3]))
        for path in paths
            draw_path!(list, path, v.bounds, px, py, color, 2f0; dashed=true)
        end
    end
    if v.trajectory
        series = visible_orbits(v.cache, v.seeds, ORBIT_COLORS)
        draw_orbits!(list, series, v.seeds, v.bounds, px, py)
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
    title = v.screen == 1 ? PORTRAIT_TITLE : DIAGRAM_TITLE
    begin_panel!(ui, title; weight=1f0)
    ui_canvas!(ui, CANVAS; width=200f0, height=200f0, weight=1f0)
    end_container!(ui)
    end_container!(ui)
    end_base!(ui, list)
    r, active = begin_canvas!(ui, list, CANVAS)
    if r.w > 100 && r.h > 80
        portrait!(list, v, viewport(r,v), ui.input, active, ui.atlas)
    end
    end_canvas!(ui, list)
    end_overlays!(ui, list)
end
