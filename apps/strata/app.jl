using Strata
using PhasePortraitApp

const CANVAS = widget_id("portrait")
const COLORS = (rgba(101,134,154), rgba(54,211,177), rgba(252,167,85), rgba(159,164,255))

Base.@kwdef mutable struct Viewer
    cache::Cache = Cache()
    λ::Float32 = 1f0
    final_time::Float64 = Portrait().final_time
    time_input::TextBuffer = TextBuffer(string(final_time))
    limits::NTuple{4,TextBuffer} = TextBuffer.(("-3", "3", "-4", "4"))
    bounds::NTuple{4,Float64} = Portrait().bounds
    seed::NTuple{2,Float64} = Portrait().seed
    trajectory::Bool = true
    field::Bool = true
    nullclines::Bool = true
    equal::Bool = true
    failed::Bool = false
end

function controls!(ui, v)
    begin_panel!(ui, "Van der Pol"; width=265f0, gap=9f0)
    ui_label!(ui, "x' = y")
    ui_label!(ui, "y' = λ(1 - x²)y - x")
    v.λ = ui_slider!(ui, widget_id("lambda"), "λ", v.λ, 0f0, 5f0; width=220f0)
    begin_hstack!(ui; height=38f0)
    ui_label!(ui, "Final time")
    ui_text_input!(ui, widget_id("final_time"), v.time_input; width=102f0)
    end_container!(ui)
    requested_time = parse_final_time(text_buffer_string(v.time_input))
    if isnothing(requested_time)
        ui_label!(ui, "Use a finite, positive time."; color=COLORS[3])
    else
        v.final_time = requested_time
    end
    for (i,name) in ((1,"x"), (3,"y"))
        ui_label!(ui, "$name limits   /   min, max")
        begin_hstack!(ui; height=38f0)
        for j in i:i+1
            ui_text_input!(ui, widget_id("limit$j"), v.limits[j]; width=102f0)
        end
        end_container!(ui)
    end
    limits = parsebounds(map(text_buffer_string, v.limits))
    if isnothing(limits)
        ui_label!(ui, "Finite min < max required"; color=COLORS[3])
        ui_label!(ui, "Span must be finite."; color=COLORS[3])
    else
        v.bounds = limits
    end
    v.equal = ui_toggle!(ui, widget_id("units"), "Equal units", v.equal)
    v.trajectory = ui_toggle!(ui, widget_id("orbit"), "Trajectory", v.trajectory)
    v.field = ui_toggle!(ui, widget_id("field"), "Direction field", v.field)
    v.nullclines = ui_toggle!(ui, widget_id("zeros"), "Nullclines", v.nullclines)
    ui_label!(ui, "x' = 0"; color=COLORS[2])
    ui_label!(ui, "y' = 0"; color=COLORS[3])
    ui_label!(ui, "Start: $(round.(v.seed; sigdigits=4))")
    if v.failed && v.trajectory
        ui_label!(ui, "Trajectory unavailable."; color=COLORS[3])
        ui_label!(ui, "Try another point or λ."; color=COLORS[3])
    end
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

function portrait!(list, v, box, input, interactive, atlas)
    a,b,c,d = v.bounds
    box.w > 0 && box.h > 0 || return
    px(x) = Float32(box.x + (x-a)/(b-a) * box.w)
    py(y) = Float32(box.y + (d-y)/(d-c) * box.h)
    if interactive && input.mouse_clicked
        x = a + (input.mouse_x-box.x)/box.w * (b-a)
        y = d - (input.mouse_y-box.y)/box.h * (d-c)
        if validseed((x,y)) && a <= x <= b && c <= y <= d
            v.seed = (x,y)
        end
    end
    p = Portrait(; λ=v.λ, final_time=v.final_time, bounds=v.bounds, seed=v.seed, trajectory=v.trajectory,
                 field=v.field, nullclines=v.nullclines, equal=v.equal)
    layers = layers!(v.cache, p)
    v.failed = trajectory_failed(p, layers)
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
    for (paths,color,width) in zip(values(layers), COLORS, (1f0,2f0,2f0,2.5f0))
        for path in paths, i in 2:length(path)
            segment = clip_segment(path[i-1]..., path[i]..., v.bounds)
            isnothing(segment) && continue
            x, y, u, w = segment
            draw!(list, Line(px(x),py(y),px(u),py(w)), Stroke(color,width))
        end
    end
    if v.trajectory && a <= v.seed[1] <= b && c <= v.seed[2] <= d
        draw!(list, Circle(px(v.seed[1]),py(v.seed[2]),5f0), Fill(rgba(255,255,255)))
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
