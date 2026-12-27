const LINE_OPTIONS = ["Custom equation", [e.name for e in PHASE_LINES]...]
const TIME_OPTIONS = ["Custom equation", [e.name for e in TIME_EQUATIONS]...]

Base.@kwdef mutable struct ScalarEditor
    timed::Bool
    selection::Int32 = 2
    system::PlanarSystem = scalar_system(first(timed ? TIME_EQUATIONS : PHASE_LINES).rhs, timed)
    settings::Vector{Parameter} = parameter_settings(system, Parameter[])
    ranges::Vector{TextBuffer} = range_buffers(settings)
    equation::TextBuffer = TextBuffer(system.rhs[2]; capacity=1024)
    editing::Bool = false
    error::String = ""
    bounds::NTuple{4,Float64} = timed ? (-6.,6.,-3.,3.) : (-2.,2.,-1.5,1.5)
    inputs::Vector{TextBuffer} = bound_buffers(bounds)
    final_time::Float64 = 12.
    time_input::TextBuffer = TextBuffer(string(final_time))
    density::Int = 15
    direction::Int32 = 3
    mode::Int32 = 2
    seeds::Path = timed ? [(0.,0.)] : Point[]
    trajectory::Bool = true
    show_graph::Bool = true
    field::Bool = true
    critical::Bool = true
    inflection::Bool = true
    failed::Bool = false
    cache::Cache = Cache()
    line::typeof(LineCache()) = LineCache()
end

scalar_editor(v) = v.screen == 3 ? v.line : v.timeplot

function edit_scalar!(ed, rhs, example=1)
    try
        ed.system = scalar_system(rhs, ed.timed)
    catch err
        err isa ArgumentError || rethrow()
        ed.error = err.msg::String
        return
    end
    ed.selection = Int32(example)
    ed.settings = parameter_settings(ed.system, example == 1 ? ed.settings : Parameter[])
    ed.ranges = range_buffers(ed.settings)
    ed.error = ""
end

function scalar_controls!(ui, v, input!::F) where {F}
    ed = scalar_editor(v)
    id = widget_id("ode_rhs")
    begin_hstack!(ui; height=32f0, gap=4f0)
    ui_label!(ui, "x' =")
    input!(ui, id, ed.equation; width=234f0, height=32f0)
    end_container!(ui)
    focused = ui.focus.focused_id == id
    if ui_button!(ui, widget_id("apply_ode"), "Apply equation"; height=30f0) ||
       (ed.editing && !focused) || (focused && ui.input.last_key in (Strata.KEY_RETURN,Strata.KEY_TAB))
        edit_scalar!(ed, text_buffer_string(ed.equation))
    end
    ed.editing = focused
    isempty(ed.error) || ui_label!(ui, ed.error; color=COLORS[3])
    parameters_and_limits!(ui, ed, input!, ed.timed ? ("t","x") : ("x","f(x)"))
    if ed.timed
        density_control!(ui, ed)
        ed.field = ui_toggle!(ui, widget_id("field"), "Direction field (1, f)", ed.field)
        ed.critical = ui_toggle!(ui, widget_id("critical"), "Long dashes: x' = 0", ed.critical)
        ed.inflection = ui_toggle!(ui, widget_id("inflection"), "Short dashes: x'' = 0", ed.inflection)
        ed.trajectory = ui_toggle!(ui, widget_id("orbit"), "Trajectory", ed.trajectory)
        orbit_controls!(ui, ed)
        duration_control!(ui, ed, input!, "Duration")
    else
        ed.show_graph = ui_toggle!(ui, widget_id("ode_graph"), "Show graph y = f(x)", ed.show_graph)
        ui_label!(ui, "Flow on the x-axis")
        ui_label!(ui, "Arrows point toward increasing time."; size_px=15f0)
        ui_label!(ui, "Fixed points: " * string(length(ed.line.value.roots)))
    end
    cursor_label!(ui, v)
end

function scalar_plot!(list, v, box, px, py, input, interactive, palette, field_color)
    ed = scalar_editor(v)
    p = Portrait(; system=with_parameters(ed.system, [s.value for s in ed.settings]),
                 bounds=ed.bounds, density=ed.density, final_time=ed.final_time,
                 direction=DIRECTIONS[ed.direction], trajectory=ed.trajectory, field=ed.field,
                 nullclines=ed.critical || ed.inflection)
    first_color = v.style == 1 ? COLORS[2] : rgba(palette.dx...)
    second_color = v.style == 1 ? COLORS[3] : rgba(palette.dy...)
    if ed.timed
        select_seed!(v, ed, box, ed.bounds, input, interactive)
        layers = layers!(ed.cache, p, ed.seeds)
        ed.failed = trajectory_failed(p, layers, length(ed.seeds))
        for path in layers.field
            draw_path!(list, path, ed.bounds, px, py, field_color, 1f0)
        end
        for (visible, paths, color, dash) in ((ed.critical,layers.dx,first_color,9f0),
                                               (ed.inflection,layers.dy,second_color,4f0))
            visible || continue
            for path in paths
                draw_path!(list, path, ed.bounds, px, py, color, 2f0; dashed=true, dash_length=dash)
            end
        end
        if ed.trajectory
            placement = arrow_placement(v.style, v.arrow_placement)
            series = visible_orbits(ed.cache, ed.seeds, ORBIT_COLORS, placement)
            draw_orbits!(list, series, ed.seeds, ed.bounds, px, py, v)
        end
        return
    end
    line = phase_line!(ed.line, p)
    if ed.show_graph
        for path in line.graph
            draw_path!(list, path, ed.bounds, px, py, first_color, 2.5f0; dashed=true)
        end
    end
    a,b,c,d = ed.bounds
    c <= 0 <= d || return
    draw!(list, Line(px(a),py(0.),px(b),py(0.)), Stroke(field_color,1f0))
    color = v.style == 1 ? ORBIT_COLORS[1] : rgba(palette.curve...)
    for path in line.orbits
        draw_path!(list, path, ed.bounds, px, py, color, 3f0)
        size = min(13f0, abs(px(path[2][1])-px(path[1][1]))/2)
        draw_direction!(list, path[1], path[2], px, py, color, size)
    end
    for (x,y) in line.roots
        draw!(list, Circle(px(x),py(y),5f0), Fill(v.style == 1 ? FIXED_COLOR : rgba(palette.ink...)))
    end
end
