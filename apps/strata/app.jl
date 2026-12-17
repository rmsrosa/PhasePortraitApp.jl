using Strata
using PhasePortraitApp

const CANVAS = widget_id("portrait")
const COLORS = (rgba(101,134,154), rgba(54,211,177), rgba(252,167,85), rgba(159,164,255))

Base.@kwdef mutable struct Viewer
    cache::Cache = Cache()
    λ::Float32 = 1f0
    limits::NTuple{4,TextBuffer} = TextBuffer.(("-3", "3", "-4", "4"))
    bounds::NTuple{4,Float64} = Portrait().bounds
    seed::NTuple{2,Float64} = Portrait().seed
    trajectory::Bool = true
    field::Bool = true
    nullclines::Bool = true
    equal::Bool = true
end

function controls!(ui, v)
    begin_panel!(ui, "Van der Pol"; width=265f0, gap=9f0)
    ui_label!(ui, "x' = y")
    ui_label!(ui, "y' = λ(1 - x²)y - x")
    v.λ = ui_slider!(ui, widget_id("lambda"), "λ", v.λ, 0f0, 5f0; width=220f0)
    for (i,name) in ((1,"x"), (3,"y"))
        ui_label!(ui, "$name limits   /   min, max")
        begin_hstack!(ui; height=38f0)
        for j in i:i+1
            ui_text_input!(ui, widget_id("limit$j"), v.limits[j]; width=102f0)
        end
        end_container!(ui)
    end
    limits = map(t -> tryparse(Float64, text_buffer_string(t)), v.limits)
    a,b,c,d = limits
    if all(!isnothing, limits) && -20 <= a < b <= 20 && -20 <= c < d <= 20
        v.bounds = limits
    else
        ui_label!(ui, "Increasing limits in [-20,20]", color=COLORS[3])
    end
    v.equal = ui_toggle!(ui, widget_id("units"), "Equal units", v.equal)
    v.trajectory = ui_toggle!(ui, widget_id("orbit"), "Trajectory", v.trajectory)
    v.field = ui_toggle!(ui, widget_id("field"), "Direction field", v.field)
    v.nullclines = ui_toggle!(ui, widget_id("zeros"), "Nullclines", v.nullclines)
    ui_label!(ui, "x' = 0"; color=COLORS[2])
    ui_label!(ui, "y' = 0"; color=COLORS[3])
    ui_label!(ui, "Start: $(round.(v.seed; digits=2))")
    end_container!(ui)
end

function viewport(r, v)
    a,b,c,d = v.bounds
    width, height = r.w - 86, r.h - 64
    if v.equal
        scale = min(width/(b-a), height/(d-c))
        width, height = scale*(b-a), scale*(d-c)
    end
    return Rect(Float32(r.x+(r.w-width)/2+12), Float32(r.y+(r.h-height)/2-6),
                Float32(width), Float32(height))
end

function portrait!(list, v, box, input, interactive, atlas)
    a,b,c,d = v.bounds
    sx, sy = box.w/(b-a), box.h/(d-c)
    px(x) = Float32(box.x + (x-a)*sx)
    py(y) = Float32(box.y + (d-y)*sy)
    if interactive && input.mouse_clicked
        x = a + (input.mouse_x-box.x)/sx
        y = d - (input.mouse_y-box.y)/sy
        if a <= x <= b && c <= y <= d
            v.seed = (x,y)
        end
    end
    p = Portrait(; λ=v.λ, bounds=v.bounds, seed=v.seed, trajectory=v.trajectory,
                 field=v.field, nullclines=v.nullclines, equal=v.equal)
    layers = layers!(v.cache, p)
    draw!(list, box, Fill(rgba(16,30,48)))
    ink = rgba(180,198,218)
    grid = Stroke(rgba(44,64,85), 1f0)
    label(x,y,t) = draw_sdf_text!(list, atlas, x, y, t, 14f0, ink)
    for x in range(a,b; length=5)
        draw!(list, Line(px(x),py(c),px(x),py(d)), grid)
        label(px(x)-12, py(c)+8, string(round(x; digits=2)))
    end
    for y in range(c,d; length=5)
        draw!(list, Line(px(a),py(y),px(b),py(y)), grid)
        label(px(a)-50, py(y)-5, string(round(y; digits=2)))
    end
    label(px(b)+18,py(c)-5,"x")
    label(px(a)-4,py(d)-19,"y")
    set_clip!(list, box.x,box.y,box.w,box.h)
    for (paths,color,width) in zip(values(layers), COLORS, (1f0,2f0,2f0,2.5f0))
        for path in paths, i in 2:length(path)
            x,y = path[i-1]
            u,w = path[i]
            draw!(list, Line(px(x),py(y),px(u),py(w)), Stroke(color,width))
        end
    end
    if v.trajectory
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
