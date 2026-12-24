const VIEWS = ["Phase portrait", "Bifurcation diagram"]
const DIAGRAM_OPTIONS = ["Custom equation", [e.name for e in BIFURCATIONS]...]
const BRANCH_COLORS = (rgba(54,211,177), rgba(255,139,110), rgba(254,214,105))

bound_buffers(bounds) = TextBuffer[TextBuffer(string(x)) for x in bounds]
fixed_buffers(model) = TextBuffer[TextBuffer(string(p.value)) for p in model.settings]

Base.@kwdef mutable struct DiagramEditor
    model::Bifurcation = Bifurcation()
    selected::Int32 = 2
    equation::TextBuffer = TextBuffer(model.rhs; capacity=1024)
    editing::Bool = false
    error::String = ""
    inputs::Vector{TextBuffer} = bound_buffers(diagram_bounds(model))
    fixed::Vector{TextBuffer} = fixed_buffers(model)
    density::Int = 15
    show_slice::Bool = false
    inspected::Point = (NaN,NaN)
    fraction::Float32 = 0.5f0
    mode::Int32 = 2
    direction::Int32 = 1
    seeds::Path = Point[]
    field::Bool = true
    trajectory::Bool = true
end

function refresh_diagram!(ed)
    empty!(ed.seeds)
    ed.inspected = (NaN,NaN)
    ed.inputs = bound_buffers(diagram_bounds(ed.model))
    ed.fixed = fixed_buffers(ed.model)
    ed.error = ""
end

function apply_scalar!(ed)
    rhs = text_buffer_string(ed.equation)
    if rhs != ed.model.rhs
        try
            ed.model = Bifurcation(rhs, ed.model)
        catch err
            err isa ArgumentError || rethrow()
            ed.error = err.msg::String
            return
        end
        ed.selected = 1
        refresh_diagram!(ed)
    end
    ed.error = ""
end

function diagram_controls!(ui, ed, input!::F, style) where {F}
    selected = ui_dropdown!(ui, widget_id("scalar_examples"), ed.selected, DIAGRAM_OPTIONS; width=272f0)
    if selected != ed.selected
        ed.selected = selected
        if selected > 1
            ed.model = Bifurcation(BIFURCATIONS[selected-1].rhs)
            ed.equation = TextBuffer(ed.model.rhs; capacity=1024)
            refresh_diagram!(ed)
        end
    end
    begin_hstack!(ui; height=32f0, gap=4f0)
    ui_label!(ui, "x' =")
    input!(ui, widget_id("scalar_rhs"), ed.equation; width=234f0, height=32f0)
    end_container!(ui)
    apply = ui_button!(ui, widget_id("apply_scalar"), "Apply equation"; height=30f0)
    focused = ui.focus.focused_id == widget_id("scalar_rhs")
    if apply || (ed.editing && !focused) ||
       (focused && ui.input.last_key in (Strata.KEY_RETURN, Strata.KEY_TAB))
        apply_scalar!(ed)
    end
    ed.editing = focused
    isempty(ed.error) || ui_label!(ui, ed.error; color=COLORS[3])
    model = ed.model
    names = [p.name for p in model.settings]
    ui_label!(ui, "Sweep parameter")
    axis = ui_dropdown!(ui, widget_id("sweep"), Int32(model.sweep), names; width=272f0)
    if axis != model.sweep
        select_sweep!(model, axis)
        refresh_diagram!(ed)
    end
    limits_row!(ui, ed.inputs, 1, names[axis], "diagram_limit", input!)
    limits_row!(ui, ed.inputs, 3, "x", "diagram_limit", input!)
    for (i, p) in enumerate(model.settings)
        i == axis && continue
        begin_hstack!(ui; height=36f0, gap=4f0)
        ui_label!(ui, "Fixed " * p.name)
        ed.fixed[i] = stepper!(ui, "fixed$i", ed.fixed[i], input!)
        end_container!(ui)
    end
    limits = parsebounds(map(text_buffer_string, ed.inputs))
    values = [something(tryparse(Float64, text_buffer_string(buf)), NaN) for buf in ed.fixed]
    if isnothing(limits)
        ui_label!(ui, "Use finite, increasing limits."; color=COLORS[3])
    elseif !set_diagram!(model, limits, values)
        ui_label!(ui, "Use finite fixed values."; color=COLORS[3])
    end
    ui_label!(ui, "Equilibria   /   f(x, " * names[axis] * ") = 0")
    if style == 1
        ui_label!(ui, "Stable", color=BRANCH_COLORS[1])
        ui_label!(ui, "Unstable", color=BRANCH_COLORS[2])
        ui_label!(ui, "Inconclusive linearization", color=BRANCH_COLORS[3])
    else
        ui_label!(ui, "Solid: stable    Dashed: unstable"; size_px=15f0)
        ui_label!(ui, "Diamond: inconclusive slope"; size_px=15f0)
        ed.show_slice = ui_toggle!(ui, widget_id("slice"), "Parameter slice", ed.show_slice)
        if ed.show_slice
            ed.fraction = ui_slider!(ui, widget_id("slice_fraction"), "Relative position",
                                     ed.fraction, 0f0, 1f0; width=260f0)
            p = round(slice_position(model, ed.fraction); sigdigits=5)
            ui_label!(ui, names[axis] * " = " * string(p))
            ui_label!(ui, "Filled: stable    Open: unstable"; size_px=15f0)
        end
    end
    d = diagram!(model)
    if d.truncated
        ui_label!(ui, "Sample limit reached. Zoom in."; color=COLORS[3])
    elseif isempty(d.stable) && isempty(d.unstable) && isempty(d.inconclusive)
        ui_label!(ui, "No isolated roots detected in view.")
    end
    density_control!(ui, ed)
    ed.field = ui_toggle!(ui, widget_id("diagram_field"), "Direction field", ed.field)
    ed.trajectory = ui_toggle!(ui, widget_id("diagram_orbit"), "Trajectory", ed.trajectory)
    orbit_controls!(ui, ed)
    if ed.trajectory && !isempty(ed.seeds)
        t = last(diagram_orbits!(model, ed.seeds, DIRECTIONS[ed.direction])).duration
        time = isfinite(t) ? string(round(t; sigdigits=4)) : "—"
        ui_label!(ui, "Estimated time: $time")
    end
end
