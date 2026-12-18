using Strata
using PhasePortraitApp
include("../orbits.jl")

const CANVAS = widget_id("portrait")
const COLORS = (rgba(101,134,154), rgba(54,211,177), rgba(252,167,85))
const ORBIT_COLORS = (rgba(159,164,255), rgba(189,222,96), rgba(215,147,255),
                      rgba(90,195,255), rgba(247,222,148))

Base.@kwdef mutable struct Viewer
    cache::Cache = Cache()
    λ::Float32 = 1f0
    final_time::Float64 = Portrait().final_time
    time_input::TextBuffer = TextBuffer(string(final_time))
    inputs::Vector{TextBuffer} = TextBuffer.(["0", "5", "-3", "3", "-4", "4"])
    λbounds::NTuple{2,Float32} = (0f0, 5f0)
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

const MODES = ["Single trajectory", "Multiple trajectories"]
const FIXED_COLOR = rgba(252, 90, 134)

function stepper!(ui, key, buffer)
    ui_text_input!(ui, widget_id(key), buffer; width=94f0, height=36f0)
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

function controls!(ui, v)
    begin_panel!(ui, "Van der Pol"; width=344f0, gap=4f0, padding=Edges(10f0))
    begin_scroll!(ui, widget_id("controls"); gap=5f0, padding=Edges(4f0))
    ui_label!(ui, "x' = y")
    ui_label!(ui, "y' = λ(1 - x²)y - x")
    lo, hi = v.λbounds
    v.λ = ui_slider!(ui, widget_id("lambda"), "λ", v.λ, lo, hi; width=260f0)
    for (i,name) in ((1,"λ"), (3,"x"), (5,"y"))
        ui_label!(ui, "$name min                         $name max"; size_px=14f0)
        begin_hstack!(ui; height=36f0, gap=4f0)
        for j in i:i+1
            v.inputs[j] = stepper!(ui, "limit$j", v.inputs[j])
        end
        end_container!(ui)
    end
    span = parse_limits(text_buffer_string(v.inputs[1]), text_buffer_string(v.inputs[2]))
    if isnothing(span) || !(0 < Float32(span[2]) - Float32(span[1]) < Inf)
        ui_label!(ui, "Use finite, increasing λ limits."; color=COLORS[3])
    else
        v.λbounds = Float32.(span)
        v.λ = clamp(v.λ, v.λbounds...)
    end
    limits = parsebounds(map(text_buffer_string, v.inputs[3:6]))
    if isnothing(limits)
        ui_label!(ui, "Use finite, increasing limits."; color=COLORS[3])
    else
        v.bounds = limits
    end
    v.density = round(Int, ui_slider!(ui, widget_id("density"), "Grid density",
        Float32(v.density), Float32(first(DENSITIES)), Float32(last(DENSITIES));
        width=260f0, is_int=true))
    v.equal = ui_toggle!(ui, widget_id("units"), "Equal units", v.equal)
    v.trajectory = ui_toggle!(ui, widget_id("orbit"), "Trajectory", v.trajectory)
    v.field = ui_toggle!(ui, widget_id("field"), "Direction field", v.field)
    v.nullclines = ui_toggle!(ui, widget_id("zeros"), "Nullclines", v.nullclines)
    begin_hstack!(ui; height=21f0)
    ui_label!(ui, "x' = 0"; color=COLORS[2])
    ui_label!(ui, "y' = 0"; color=COLORS[3])
    ui_label!(ui, "Fixed point"; color=FIXED_COLOR)
    end_container!(ui)
    v.mode = ui_radio_group!(ui, widget_id("mode"), MODES, v.mode)
    if v.mode == 1 && length(v.seeds) > 1
        v.seeds = [last(v.seeds)]
    end
    if ui_button!(ui, widget_id("clear"), "Clear orbits"; height=32f0, variant=VARIANT_SECONDARY)
        empty!(v.seeds)
    end
    start = isempty(v.seeds) ? "—" : string(round.(last(v.seeds); sigdigits=4))
    ui_label!(ui, "Start: $start")
    point = cursor_point(viewport(widget_rect(ui, CANVAS), v), v.bounds, ui.input)
    readout = isnothing(point) ? "( , )" : string(round.(point; sigdigits=4))
    ui_label!(ui, "Cursor: $readout")
    begin_hstack!(ui; height=36f0, gap=4f0)
    ui_label!(ui, "Final time")
    v.time_input = stepper!(ui, "final_time", v.time_input)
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
    end_scroll!(ui)
    end_container!(ui)
end

function viewport(r, v)
    a,b,c,d = v.bounds
    width, height = r.w - 86, r.h - 64
    if v.equal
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

function portrait!(list, v, box, input, interactive, atlas)
    a,b,c,d = v.bounds
    box.w > 0 && box.h > 0 || return
    px(x) = Float32(box.x + (x-a)/(b-a) * box.w)
    py(y) = Float32(box.y + (d-y)/(d-c) * box.h)
    if interactive && input.mouse_clicked
        point = cursor_point(box, v.bounds, input)
        if !isnothing(point)
            v.mode == 1 && empty!(v.seeds)
            push!(v.seeds, point)
        end
    end
    p = Portrait(; λ=v.λ, final_time=v.final_time, bounds=v.bounds, density=v.density, trajectory=v.trajectory,
                 field=v.field, nullclines=v.nullclines, equal=v.equal)
    layers = layers!(v.cache, p, v.seeds)
    v.failed = trajectory_failed(p, layers, length(v.seeds))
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
    label(px(b)+18,py(c)-5,"x")
    label(px(a)-4,py(d)-19,"y")
    set_clip!(list, box.x,box.y,box.w,box.h)
    for path in layers.field
        draw_path!(list, path, v.bounds, px, py, COLORS[1], 1f0)
    end
    for (paths, color) in ((layers.dx, COLORS[2]), (layers.dy, COLORS[3]))
        for path in paths
            draw_path!(list, path, v.bounds, px, py, color, 2f0; dashed=true)
        end
    end
    if v.trajectory
        for (path, color) in visible_orbits(v.cache, v.seeds, ORBIT_COLORS)
            draw_path!(list, path, v.bounds, px, py, color, 2.5f0)
            for i in arrow_indices(path, v.bounds)
                draw_direction!(list, path[i-1], path[i], px, py, color)
            end
        end
        for (i, (x,y)) in enumerate(v.seeds)
            a <= x <= b && c <= y <= d || continue
            dot = Circle(px(x), py(y), 5f0)
            draw!(list, dot, Fill(ORBIT_COLORS[mod1(i, length(ORBIT_COLORS))]))
            draw!(list, dot, Stroke(rgba(255,255,255), 1.5f0))
        end
    end
    for (x,y) in fixedpoints(p)
        a <= x <= b && c <= y <= d || continue
        dot = Circle(px(x), py(y), 6f0)
        draw!(list, dot, Fill(FIXED_COLOR))
        draw!(list, dot, Stroke(rgba(255,255,255), 1.5f0))
    end
end

function render!(list, v, ui, width, height, metrics)
    reset!(list)
    begin_frame!(ui, Rect(0f0,0f0,width,height), 0.016f0)
    begin_hstack!(ui; padding=Edges(12f0), weight=1f0)
    controls!(ui, v)
    begin_panel!(ui, "Phase portrait    /    Click to set the initial point"; weight=1f0)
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

if abspath(PROGRAM_FILE) == @__FILE__
    config = AppConfig(; title="Phase portrait", width=1100, height=800)
    exit(run_app!(Viewer(), render!; config, args=ARGS))
end
