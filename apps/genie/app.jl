using Genie, Stipple, Stipple.ReactiveTools, StipplePlotly
using PhasePortraitApp
include("../orbits.jl")
include("../presentation.jl")
include("../navigation.jl")

const APP_VERSION = "v$(pkgversion(PhasePortraitApp))"
const ORBIT_COLORS = ("#3f48be", "#50751b", "#883db6", "#0875a8", "#87532f")

function trace(paths, color, width; dash="solid")
    x, y = Union{Nothing,Float64}[], Union{Nothing,Float64}[]
    for path in paths
        for (a,b) in path
            push!(x, a)
            push!(y, b)
        end
        push!(x, nothing)
        push!(y, nothing)
    end
    return (; x, y, type="scatter", mode="lines", line=(; color, width, dash))
end

function direction_trace(path, bounds, color, count, size, placement=ARC_ARROWS)
    steps = arrow_steps(path, bounds, count, placement)
    # Plotly uses the preceding hidden marker to orient each visible arrow.
    points = Point[p for pair in steps for p in pair]
    marker = (; symbol="arrow", angleref="previous", size=repeat([0, size], length(steps)),
              color, line=(width=0,))
    return (; x=first.(points), y=last.(points), mode="markers", marker, name="Direction")
end

css(rgb) = "rgb($(join(rgb, ",")))"

function display_options(style, count, size, placement, show_starts)
    colors = plot_colors(style)
    classic = style == 1
    return (; classic, show_starts, ink=css(colors.ink), paper=classic ? "white" : css(colors.paper),
            curve=css(colors.curve), accent=css(colors.accent),
            field=classic ? "#89a7b6" : css(colors.field),
            dx=classic ? "#099384" : css(colors.dx), dy=classic ? "#dc762b" : css(colors.dy),
            orbits=classic ? ORBIT_COLORS : (css(colors.curve),),
            placement=arrow_placement(style, placement), count, size=classic ? 14 : size)
end

function orbit_traces!(data, series, markers, bounds, opts)
    directions = Any[]
    for (path, index) in series
        color = opts.orbits[mod1(index, length(opts.orbits))]
        push!(data, (; trace((path,), color, 2.6)..., name="Orbit", meta=(seed=index-1,)))
        push!(directions, direction_trace(path, bounds, color, opts.count, opts.size, opts.placement))
    end
    append!(data, directions)
    opts.show_starts || return
    colors = [opts.orbits[mod1(i, length(opts.orbits))] for i in eachindex(markers)]
    push!(data, (; x=first.(markers), y=last.(markers), mode="markers", name="Start",
                 marker=(size=11, color=colors, line=(width=2, color="white"))))
end

function equilibrium_trace(points, kinds, opts)
    symbol = [k == :uncertain ? "diamond" : "circle" for k in kinds]
    color = [k == :uncertain ? opts.accent : k == :stable ? opts.ink : opts.paper for k in kinds]
    marker = (; symbol, color, size=13, line=(color=opts.ink, width=2))
    return (; x=first.(points), y=last.(points), mode="markers", marker)
end

# Layer a semicircle of fixed pixel size over each saddle's open marker.
function saddle_shape((x,y), ink)
    return (; type="path", xref="x", yref="y", xanchor=x, yanchor=y,
              xsizemode="pixel", ysizemode="pixel", fillcolor=ink, line=(width=0,),
              path="M 0,-6 C -3.31,-6 -6,-3.31 -6,0 C -6,3.31 -3.31,6 0,6 Z")
end

function manifold_traces!(data, m, p, opts, visible, colors)
    for (i, paths) in enumerate((m.stable, m.unstable))
        visible[i] && !isempty(paths) || continue
        color = css(colors[i])
        name = i == 1 ? "Stable manifold" : "Unstable manifold"
        dash = i == 1 ? "solid" : "dash"
        push!(data, (; trace(paths, color, 2.6; dash)..., name))
        for path in paths
            count = opts.classic ? 2 : opts.count
            push!(data, direction_trace(path, p.bounds, color, count, opts.size))
        end
    end
end

function figure_for(s, p, seeds, cache, opts, manifolds, visible, colors)
    markers = p.trajectory ? seeds : Point[]
    a,b,c,d = p.bounds
    data = Any[trace(s.field, opts.field, 1.1), trace(s.dx, opts.dx, 2; dash="dash"),
               trace(s.dy, opts.dy, 2; dash=opts.classic ? "dash" : "dot")]
    isnothing(manifolds) || manifold_traces!(data, manifolds, p, opts, visible, colors)
    orbit_traces!(data, indexed_orbits(cache, markers, opts.placement), markers, p.bounds, opts)
    shapes = Any[]
    if opts.classic
        points = fixedpoints(p, cache)
        push!(data, (; x=first.(points), y=last.(points), mode="markers", name="Fixed point",
                     marker=(symbol="diamond", size=12, color="#bd315a", line=(width=2, color="white"))))
    else
        eqs = equilibria!(cache, p)
        points = [eq.point for eq in eqs]
        kinds = [marker_kind(eq.kind) for eq in eqs]
        text = [join((stability_label(eq.kind), string(round.(eq.point; sigdigits=4)),
                      spectrum_label(eq)), " · ") for eq in eqs]
        push!(data, (; equilibrium_trace(points, kinds, opts)..., name="Equilibria", text))
        append!(shapes, saddle_shape(eq.point, opts.ink) for eq in eqs if eq.kind == :saddle)
    end
    axis(lo, hi, name) = (; range=[lo,hi], title=(text=name,), fixedrange=true,
                           constrain="domain", gridcolor="#e3ebf0", zerolinecolor="#8399aa")
    layout = (; xaxis=axis(a,b,"x"), shapes, plot_bgcolor=opts.paper,
              yaxis=(; axis(c,d,"y")..., scaleanchor=p.equal ? "x" : false),
              margin=(l=56,r=25,t=20,b=52), showlegend=false, hovermode=false,
              dragmode=false, autosize=true)
    return Dict{String,Any}("data"=>data, "layout"=>layout)
end

function diagram_labels(model, opts)
    shapes, annotations = Any[], Any[]
    a,b,c,d = diagram_bounds(model)
    p = infinity_parameter(model)
    if !isnothing(p) && a <= p <= b
        push!(shapes, (; type="line", x0=p, x1=p, y0=c, y1=d,
                        line=(color=opts.accent, width=1.5, dash="dash")))
        push!(annotations, (; x=p, y=d, text="From infinity at λ = 0", showarrow=false,
                             xanchor=p > a+(b-a)/2 ? "right" : "left", yanchor="top",
                             bgcolor=opts.paper, font=(color=opts.ink, size=14)))
    end
    for event in critical_points!(model)
        p,x = event.point
        if semistable(event)
            push!(shapes, (; type="circle", xanchor=p, yanchor=x, xsizemode="pixel", ysizemode="pixel",
                            x0=-6, x1=6, y0=-6, y1=6, fillcolor=opts.paper, line=(color=opts.ink,width=2)),
                  saddle_shape(event.point, opts.ink))
        else
            push!(shapes, (; type="path", xanchor=p, yanchor=x, xsizemode="pixel", ysizemode="pixel",
                            path="M -7,0 L 0,7 L 7,0 L 0,-7 Z", fillcolor=opts.accent, line=(width=0,)))
        end
        push!(annotations, (; x=p, y=x, text=critical_code(event.kind), hovertext=critical_label(event),
                             showarrow=false, xshift=p>a+0.9*(b-a) ? -21 : 21,
                             yshift=x>c+0.9*(d-c) ? -17 : 17,
                             bgcolor=opts.paper, font=(color=opts.ink, size=14)))
    end
    return shapes, annotations
end

function diagram_figure(model, d, field, orbits, seeds, opts, slice)
    a, b, c, e = diagram_bounds(model)
    name = model.settings[model.sweep].name
    branch(path, name, color, size) =
        (; x=first.(path), y=last.(path), name, type="scatter", mode="markers", marker=(; color, size))
    data = Any[]
    if opts.classic
        push!(data, branch(d.stable, "Stable", "#087961", 4),
              branch(d.unstable, "Unstable", "#cc452c", 4),
              branch(d.inconclusive, "Inconclusive", "#7851aa", 9))
    end
    if !isempty(field)
        push!(data, (; trace(field, opts.field, 1.1)..., name="Direction field", hoverinfo="skip"))
    end
    if !opts.classic
        paths = branches!(model)
        push!(data, (; trace(paths.stable, opts.curve, 2.7)..., name="Stable"),
              (; trace(paths.unstable, opts.curve, 2.7; dash="dash")..., name="Unstable"),
              (; equilibrium_trace(d.inconclusive, fill(:uncertain, length(d.inconclusive)), opts)...,
                 name="Inconclusive"))
        if !isnothing(slice)
            roots = diagram_slice!(model, slice)
            push!(data, (; trace(([(slice,c),(slice,e)],), opts.ink, 1; dash="dot")...,
                         name="Parameter slice", hoverinfo="skip"))
            for (group, kind) in ((roots.stable,:stable), (roots.unstable,:unstable),
                                  (roots.inconclusive,:uncertain))
                isempty(group) && continue
                push!(data, (; equilibrium_trace(group, fill(kind,length(group)), opts)..., name=string(kind)))
            end
        end
    end
    if !isempty(seeds)
        orbit_traces!(data, indexed_diagram_orbits(orbits), seeds, diagram_bounds(model), opts)
    end
    axis(lo, hi, label) = (; range=[lo,hi], title=(text=label,), fixedrange=true,
                             gridcolor="#e3ebf0", zerolinecolor="#8399aa")
    shapes, annotations = diagram_labels(model, opts)
    layout = (; shapes, annotations, xaxis=axis(a,b,name), yaxis=axis(c,e,"x"), margin=(l=56,r=25,t=20,b=52),
              plot_bgcolor=opts.paper, showlegend=false, hovermode="closest", dragmode=false, autosize=true)
    return Dict{String,Any}("data"=>data, "layout"=>layout)
end

function diagram_fields(b)
    return [string.(collect(diagram_bounds(b))); [string(p.value) for p in b.settings]]
end

include("scalar.jl")

@app Explorer begin
    @in plot_style = 1
    @in show_starts = true
    @in hold_parameter = false
    @in arrow_mode = 0
    @in arrow_count = 3
    @in arrow_size = 12
    @in show_slice = false
    @in slice_fraction = 0.5
    @out slice_readout = ""
    @in view_mode = 1
    @in time_direction = 1
    @in diagram_direction = 1
    @in show_stable = false
    @in show_unstable = false
    @out manifold_status = ""
    @private scalar = Bifurcation()
    @in scalar_command = String[]
    @out scalar_examples = [e.name for e in BIFURCATIONS]
    @out scalar_title = first(BIFURCATIONS).name
    @out scalar_rhs = first(BIFURCATIONS).rhs
    @out scalar_names = ["λ"]
    @out sweep_index = 1
    @in scalar_inputs = diagram_fields(Bifurcation())
    @out scalar_error = ""
    @out diagram_message = ""
    @in diagram_starts = Float64[]
    @in diagram_multiple = true
    @in diagram_density = 15
    @in diagram_field = true
    @in diagram_trajectory = true
    @out diagram_time = ""
    @private diagram_revision = 0
    @private memo = Cache()
    @private system = PlanarSystem(first(EXAMPLES).rhs)
    @private settings = copy(first(EXAMPLES).params)
    @in command = String[]
    @out examples = [e.name for e in EXAMPLES]
    @out title_text = first(EXAMPLES).name
    @out equations = collect(first(EXAMPLES).rhs)
    @out names_list = ["λ"]
    @out amounts = [1.0]
    @out lows = [0.0]
    @out highs = [5.0]
    @out edit_error = ""
    @out range_error = ""
    @private revision = 0
    @private accepted = Portrait().bounds
    @private duration = Portrait().final_time
    @in time_input = string(Portrait().final_time)
    @in axis_inputs = ["-3", "3", "-4", "4"]
    @in view_request = Float64[]
    @out view_ack = 0
    @in starts = [2.,0.]
    @in multiple = false
    @in density = Portrait().density
    @in trajectory = true
    @in field = true
    @in nullclines = true
    @in equal = true
    @out message = ""
    @out figure = Dict{String,Any}("data"=>Any[], "layout"=>Dict())

    @private line_panel = ScalarPanel(timed=false)
    @private time_panel = ScalarPanel(timed=true)
    @in ode_command = String[]
    @out line_examples = [e.name for e in PHASE_LINES]
    @out time_examples = [e.name for e in TIME_EQUATIONS]
    @out ode_rhs = ""
    @out ode_title = ""
    @out ode_names = String[]
    @out ode_error = ""
    @out ode_message = ""
    @out root_count = 0
    @in ode_inputs = String[]
    @in ode_starts = [0.,0.]
    @in ode_multiple = true
    @in ode_trajectory = true
    @in ode_graph = true
    @in ode_field = true
    @in ode_critical = true
    @in ode_inflection = true
    @in ode_density = 15
    @in ode_direction = 3
    @in ode_duration = "12"
    @private ode_revision = 0

    @onchange ode_command begin
        length(ode_command) == 3 && ode_command[1] == string(view_mode) || return
        view_mode in (3,4) || return
        panel = view_mode == 3 ? line_panel : time_panel
        try
            change_ode!(panel, ode_command[2], ode_command[3])
            ode_revision += 1
        catch err
            err isa ArgumentError || rethrow()
            ode_error = err.msg
        end
    end

    @onchange view_mode, ode_revision begin
        view_mode in (3,4) || return
        panel = view_mode == 3 ? line_panel : time_panel
        ode_error = ""
        ode_title = panel.title
        ode_names = panel.system.names
        ode_rhs = panel.system.rhs[2]
        ode_inputs = [string.(collect(panel.bounds)); string.(panel.system.values)]
    end

    @onchange isready, view_mode, ode_revision, ode_inputs, ode_starts, ode_duration, ode_density, ode_direction, ode_graph, ode_field, ode_trajectory, ode_critical, ode_inflection, show_starts, plot_style, arrow_count, arrow_size, arrow_mode begin
        isready && view_mode in (3,4) || return
        plot_style in eachindex(PLOT_STYLES) && arrow_count in 1:6 && arrow_size in 8:18 || return
        arrow_mode in 0:3 && ode_direction in eachindex(DIRECTIONS) && ode_density in DENSITIES || return
        panel = view_mode == 3 ? line_panel : time_panel
        length(ode_inputs) == 4 + length(panel.system.names) || return
        limits = parsebounds(ode_inputs[1:4])
        values = [something(tryparse(Float64,s),NaN) for s in ode_inputs[5:end]]
        if isnothing(limits) || !all(isfinite,values)
            ode_message = "Use finite parameters and finite, increasing limits."
            return
        end
        panel.bounds = limits
        panel.system = with_parameters(panel.system,values)
        opts = display_options(plot_style, arrow_count, arrow_size, arrow_mode, show_starts)
        if view_mode == 3
            figure = line_figure(panel,opts,ode_graph)
            root_count = length(panel.line.value.roots)
            ode_message = ""
        else
            iseven(length(ode_starts)) && all(isfinite,ode_starts) || return
            requested = parse_final_time(ode_duration)
            isnothing(requested) || (panel.duration = requested)
            seeds = Point[(ode_starts[i],ode_starts[i+1]) for i in 1:2:length(ode_starts)]
            state = Portrait(; system=panel.system, bounds=panel.bounds, final_time=panel.duration,
                             density=ode_density, direction=DIRECTIONS[ode_direction], field=ode_field,
                             trajectory=ode_trajectory, nullclines=ode_critical || ode_inflection)
            result, warning = time_figure(panel,state,seeds,opts,ode_critical,ode_inflection)
            figure = result
            ode_message = isnothing(requested) ? "Use a finite, positive duration." : warning
        end
    end

    @onchange command begin
        isempty(command) && return
        action = command[1]
        if action == "example" && length(command) == 2
            i = tryparse(Int, command[2])
            i in eachindex(EXAMPLES) || return
            example = EXAMPLES[i]
            system = PlanarSystem(example.rhs)
            settings = copy(example.params)
            equations = collect(example.rhs)
            title_text = example.name
        elseif action == "apply" && length(command) == 3
            try
                system = PlanarSystem((command[2], command[3]))
            catch err
                err isa ArgumentError || rethrow()
                edit_error = err.msg
                return
            end
            settings = parameter_settings(system, settings)
            title_text = "Custom system"
        elseif action == "parameter" && length(command) == 5
            i = findfirst(==(command[2]), system.names)
            isnothing(i) && return
            span = parse_limits(command[4], command[5])
            value = tryparse(Float64, command[3])
            if isnothing(span) || isnothing(value) || !isfinite(value)
                range_error = "Use finite, increasing parameter limits."
                return
            end
            updated = copy(settings)
            updated[i] = Parameter(command[2], clamp(value, span...), span...)
            settings = updated
        else
            return
        end
        if action != "parameter"
            edit_error = ""
        end
        range_error = ""
        names_list = system.names
        amounts = [p.value for p in settings]
        lows = [p.lo for p in settings]
        highs = [p.hi for p in settings]
        revision += 1
    end

    @onchange scalar_command begin
        length(scalar_command) == 2 || return
        action, value = scalar_command
        previous_rhs = scalar.rhs
        if action == "example"
            i = tryparse(Int, value)
            i in eachindex(BIFURCATIONS) || return
            example = BIFURCATIONS[i]
            scalar = Bifurcation(example.rhs)
            scalar_title = example.name
        elseif action == "apply"
            try
                scalar = Bifurcation(value, scalar)
            catch err
                err isa ArgumentError || rethrow()
                scalar_error = err.msg
                return
            end
            scalar_title = "Custom equation"
        elseif action == "sweep"
            i = tryparse(Int, value)
            i in eachindex(scalar.settings) || return
            select_sweep!(scalar, i)
        else
            return
        end
        # Clearing starts triggers a synchronous redraw. Install the new
        # limits first so the previous example cannot overwrite them.
        scalar_inputs = diagram_fields(scalar)
        if action != "apply" || scalar.rhs != previous_rhs
            hold_parameter = false
            diagram_starts = Float64[]
        end
        scalar_error = ""
        scalar_rhs = scalar.rhs
        scalar_names = [p.name for p in scalar.settings]
        sweep_index = scalar.sweep
        diagram_revision += 1
    end

    # Tag gestures with their originating view, even across a mode switch.
    @onchange view_request begin
        if length(view_request) == 6
            _, mode, kx, ky, dx, dy = view_request
            if mode == view_mode
                current = view_mode == 1 ? accepted : view_mode == 2 ? diagram_bounds(scalar) :
                          view_mode == 3 ? line_panel.bounds : time_panel.bounds
                bounds = viewbounds(current, kx, ky, dx, dy)
                if !isnothing(bounds)
                    if view_mode in (3,4)
                        ode_inputs = [string.(collect(bounds)); ode_inputs[5:end]]
                    elseif view_mode == 2
                        scalar_inputs = [string.(collect(bounds)); scalar_inputs[5:end]]
                    else
                        axis_inputs = string.(collect(bounds))
                    end
                end
            end
            view_ack += 1
        end
    end

    @onchange isready, view_mode, diagram_revision, scalar_inputs, diagram_starts, diagram_density, diagram_field, diagram_trajectory, plot_style, show_starts, arrow_mode, arrow_count, arrow_size, show_slice, slice_fraction, diagram_direction begin
        isready && view_mode == 2 || return
        diagram_direction in eachindex(DIRECTIONS) || return
        plot_style in eachindex(PLOT_STYLES) && arrow_count in 1:6 && arrow_size in 8:18 || return
        arrow_mode in 0:3 || return
        opts = display_options(plot_style, arrow_count, arrow_size, arrow_mode, show_starts)
        length(scalar_inputs) == 4 + length(scalar.settings) || return
        diagram_density in DENSITIES || return
        iseven(length(diagram_starts)) && all(isfinite, diagram_starts) || return
        limits = parsebounds(scalar_inputs[1:4])
        values = [something(tryparse(Float64, text), NaN) for text in scalar_inputs[5:end]]
        valid = !isnothing(limits) && set_diagram!(scalar, limits, values)
        d = diagram!(scalar)
        diagram_message = if isnothing(limits)
            PhasePortraitApp.BOUNDS_MESSAGE
        elseif !valid
            "Use finite fixed values."
        elseif d.truncated
            "Sample limit reached. Zoom in."
        elseif isempty(d.stable) && isempty(d.unstable) && isempty(d.inconclusive)
            "No isolated roots detected in view."
        else
            ""
        end
        arrows = diagram_field ? diagram_field!(scalar, diagram_density) : PhasePortraitApp.Path[]
        seeds = diagram_trajectory ? Point[(diagram_starts[i], diagram_starts[i+1])
                                           for i in 1:2:length(diagram_starts)] : Point[]
        orbits = diagram_trajectory ? diagram_orbits!(scalar, seeds, DIRECTIONS[diagram_direction]) : PhasePortraitApp.ScalarOrbit[]
        diagram_time = if isempty(orbits)
            ""
        elseif isfinite(last(orbits).duration)
            string(round(last(orbits).duration; sigdigits=4))
        else
            "—"
        end
        0 <= slice_fraction <= 1 || return
        slice = show_slice && !opts.classic ? slice_position(scalar, slice_fraction) : nothing
        slice_readout = isnothing(slice) ? "" : string(round(slice; sigdigits=5))
        figure = diagram_figure(scalar, d, arrows, orbits, seeds, opts, slice)
    end

    @onchange isready, view_mode, revision, time_input, axis_inputs, starts, density, trajectory, field, nullclines, equal, plot_style, show_starts, arrow_mode, arrow_count, arrow_size, time_direction, show_stable, show_unstable begin
        isready && view_mode == 1 || return
        time_direction in eachindex(DIRECTIONS) || return
        plot_style in eachindex(PLOT_STYLES) && arrow_count in 1:6 && arrow_size in 8:18 || return
        arrow_mode in 0:3 || return
        opts = display_options(plot_style, arrow_count, arrow_size, arrow_mode, show_starts)
        if !iseven(length(starts)) || !all(isfinite, starts)
            message = PhasePortraitApp.SEED_MESSAGE
            return
        end
        seeds = Point[(starts[i], starts[i+1]) for i in 1:2:length(starts)]
        density in DENSITIES || return
        limits = parsebounds(axis_inputs)
        if !isnothing(limits)
            accepted = limits
        end
        requested_time = parse_final_time(time_input)
        if !isnothing(requested_time)
            duration = requested_time
        end
        state = Portrait(; system=with_parameters(system, amounts), final_time=duration, bounds=accepted, density,
                         direction=DIRECTIONS[time_direction], trajectory, field, nullclines, equal)
        paths = layers!(memo, state, seeds)
        message = if isnothing(limits)
            PhasePortraitApp.BOUNDS_MESSAGE
        elseif isnothing(requested_time)
            PhasePortraitApp.TIME_MESSAGE
        elseif trajectory_failed(state, paths, length(seeds))
            PhasePortraitApp.SOLVE_MESSAGE
        elseif trajectory && !isempty(memo.truncated)
            "Showing a partial orbit because the solver stopped before the final time."
        else
            ""
        end
        manifolds = show_stable || show_unstable ? manifolds!(memo, state) : nothing
        manifold_status = isnothing(manifolds) ? "" : manifold_message(manifolds)
        figure = figure_for(paths, state, seeds, memo, opts, manifolds, (show_stable, show_unstable),
                            manifold_colors(plot_style, false))
    end
end

# Navigation already coalesces input and waits for each acknowledgement.
# Stipple's default 300 ms debounce would add that delay to every round trip.
@debounce Explorer (starts, view_request, view_mode, ode_command, ode_inputs, ode_starts, scalar_command, scalar_inputs, diagram_starts) 0

# Plotly's point-click event snaps to traces. Map the plot background instead.
@mounted Explorer raw"""
const params = document.querySelector('#params')
const update = row => {
  this.command = ['parameter', row.dataset.name, ...Array.from(row.querySelectorAll('input'), el => el.value)]
}
params.addEventListener('input', e => {
  if (e.target.type === 'range') update(e.target.closest('.parameter'))
})
params.addEventListener('change', e => update(e.target.closest('.parameter')))
params.addEventListener('click', e => {
  if (e.target.tagName !== 'BUTTON') return
  const input = e.target.closest('.number-box').querySelector('input')
  input.value = Number(input.value) + Number(e.target.dataset.delta)
  update(e.target.closest('.parameter'))
})
const chart = document.querySelector('#chart')
const cursor = document.querySelector('#cursor')
document.querySelector('#figure-actions').addEventListener('click', async e => {
  const format = e.target.dataset.format
  if (!format) return
  const graph = chart.querySelector('.js-plotly-plot')
  const name = ['phase-portrait','bifurcation-diagram','phase-line','time-dependent'][this.view_mode-1]
  try {
    const url = await Plotly.toImage(graph, {format:'svg', width:800, height:800})
    await exportFigure(await (await fetch(url)).text(), format, name)
  } catch (err) {
    console.error(err)
    alert('Could not export the figure.')
  }
})
function coordinates(e) {
  const g = chart.querySelector('.js-plotly-plot')
  if (!g?._fullLayout) return
  const {xaxis:x, yaxis:y} = g._fullLayout
  const box = g.getBoundingClientRect()
  const u = e.clientX - box.left - x._offset
  const v = e.clientY - box.top - y._offset
  if (u>=0 && u<=x._length && v>=0 && v<=y._length)
    return [x.p2d(u), y.p2d(v)]
}
const inspection = document.querySelector('#inspection')
// Measure the visible polylines in Plotly pixels. A seed can own two paths
// or none, and colors repeat, so use the original index carried by the trace.
function nearestOrbit(g, point, radius) {
  const {xaxis:x, yaxis:y} = g._fullLayout
  const px = x.d2p(point[0]), py = y.d2p(point[1])
  let index = -1, best = radius*radius
  const starts = g.data.find(t => t.name === 'Start')
  if (starts) {
    for (let i = 0; i < starts.x.length; i++) {
      const u = x.d2p(starts.x[i]), v = y.d2p(starts.y[i])
      if (u<0 || u>x._length || v<0 || v>y._length) continue
      const d = (u-px)**2 + (v-py)**2
      if (d <= best) { best = d; index = i }
    }
    if (index >= 0 && best <= 7*7) return index
  }
  for (const trace of g.data) {
    if (!Number.isInteger(trace.meta?.seed)) continue
    let u, v
    for (let i = 0; i < trace.x.length; i++) {
      if (trace.x[i] == null || trace.y[i] == null) { u = undefined; continue }
      const a = x.d2p(trace.x[i]), b = y.d2p(trace.y[i])
      if (u !== undefined && (a !== u || b !== v)) {
        const dx = a-u, dy = b-v
        const t = Math.max(0, Math.min(1, ((px-u)*dx + (py-v)*dy)/(dx*dx + dy*dy)))
        const r = u+t*dx, s = v+t*dy
        const d = (r-px)**2 + (s-py)**2
        if (d <= best && r>=0 && r<=x._length && s>=0 && s<=y._length) {
          best = d
          index = trace.meta.seed
        }
      }
      u = a
      v = b
    }
  }
  return index
}
let drag = null
const selectSeed = (e, grabOnly=false) => {
  drag = null
  const point = coordinates(e)
  if (!point || this.view_mode === 3) return
  const g = chart.querySelector('.js-plotly-plot')
  const {xaxis:x, yaxis:y} = g._fullLayout
  inspection.textContent = ''
  if (this.view_mode === 2) {
    for (const a of g.layout.annotations || []) {
      if (!a.hovertext) continue
      const dx = x.d2p(point[0])-x.d2p(a.x), dy = y.d2p(point[1])-y.d2p(a.y)
      if (Math.hypot(dx,dy)<=10 || Math.hypot(dx-a.xshift,dy+a.yshift)<=14) {
        inspection.textContent = a.hovertext
        return
      }
    }
  } else if (this.view_mode === 1) {
    const eq = g.data.find(t => t.name === 'Equilibria')
    if (eq) {
      const i = eq.x.findIndex((px, i) =>
        Math.hypot(x.d2p(px)-x.d2p(point[0]), y.d2p(eq.y[i])-y.d2p(point[1])) <= 10)
      if (i >= 0) {
        inspection.textContent = eq.text[i]
        return
      }
    }
  }
  const key = this.view_mode === 1 ? 'starts' : this.view_mode === 2 ? 'diagram_starts' : 'ode_starts'
  const seeds = this[key]
  const index = nearestOrbit(g, point, grabOnly ? 18 : 7)
  if (index >= 0 && 2*index < seeds.length) {
    drag = {key, offset:2*index, x:e.clientX, y:e.clientY, id:e.pointerId, last:-Infinity}
    return
  }
  if (grabOnly) return
  const multiple = this.view_mode === 1 ? this.multiple :
                   this.view_mode === 2 ? this.diagram_multiple : this.ode_multiple
  if (this.view_mode === 2 && multiple && this.hold_parameter && seeds.length)
    point[0] = seeds.at(-2)
  this[key] = [...(multiple ? seeds : []), ...point]
}
const moveOrbit = (e, final=false) => {
  if (!drag || drag.id !== e.pointerId) return
  if (!drag.moving && Math.hypot(e.clientX-drag.x, e.clientY-drag.y) <= 2) return
  drag.moving = true
  const point = coordinates(e)
  if (!point || this[drag.key].length <= drag.offset) return
  // Limit round trips during motion, but always send the release position.
  const now = performance.now()
  clearTimeout(drag.timer)
  const delay = 60 - (now - drag.last)
  if (!final && delay > 0) {
    const held = drag
    held.timer = setTimeout(() => { if (drag === held) moveOrbit(e, true) }, delay)
    return
  }
  drag.last = now
  const seeds = this[drag.key].slice()
  if (drag.key === 'diagram_starts' && this.diagram_multiple && this.hold_parameter)
    point[0] = seeds[drag.offset]
  if (seeds[drag.offset] === point[0] && seeds[drag.offset+1] === point[1]) return
  seeds.splice(drag.offset, 2, ...point)
  this[drag.key] = seeds
}
chart.addEventListener('pointerdown', e => {
  if (e.pointerType === 'touch' || !e.isPrimary || e.button !== 0) return
  selectSeed(e)
  if (drag) chart.setPointerCapture(e.pointerId)
}, true)
chart.addEventListener('pointermove', e => {
  if (drag && (e.buttons & 1)) moveOrbit(e)
}, true)
chart.addEventListener('pointerup', e => {
  if (drag && drag.id === e.pointerId) {
    moveOrbit(e, true)
    drag = null
  }
}, true)
chart.addEventListener('lostpointercapture', e => {
  if (drag?.id === e.pointerId) drag = null
})
const plotRect = () => chart.querySelector('.nsewdrag')?.getBoundingClientRect()
// Plotly.react carries the old scaleanchor input ranges across figures.
// Recompute them from the new limits instead of expanding the zoomed axes.
this.$watch('figure', () => {
  inspection.textContent = ''
  const layout = chart.querySelector('.js-plotly-plot')?._fullLayout
  if (!layout) return
  delete layout.xaxis._inputRange
  delete layout.yaxis._inputRange
}, {flush:'sync'})
// Keep a single request in flight across the Stipple connection.
let pending = null, busy = false, sequence = 0
const sendView = () => {
  if (busy || !pending) return
  busy = true
  this.view_request = [++sequence, Number(this.view_mode), ...pending]
  pending = null
}
this.$watch('view_ack', () => { busy = false; sendView() })
this.$watch('view_mode', () => { pending = null; drag = null })
bindPlotGestures(chart, plotRect, () => this.view_mode === 1 && this.equal, view => {
  pending = pending ? composeViews(pending, view) : view
  sendView()
}, e => { selectSeed(e); drag = null }, {
  start: e => selectSeed(e, true),
  move: e => moveOrbit(e),
  end: e => { if (e) moveOrbit(e, true); drag = null }
})
document.addEventListener('pointermove', e => {
  const point = coordinates(e)
  cursor.textContent = point ? point.map(x => Number(x.toPrecision(4))).join(', ') : ' , '
})
document.addEventListener('pointerleave', () => { cursor.textContent = ' , ' })
"""

function number_box(key, label, index=nothing)
    value = isnothing(index) ? key : "axis_inputs[$index]"
    assign(expr) = isnothing(index) ? "$key = $expr" : "axis_inputs = axis_inputs.with($index, $expr)"
    return """
    <div class="number-box">
      <input id="$key" aria-label="$label" type="number" step="any" :value="$value"
             v-on:change="e => $(assign("e.target.value"))">
      <div class="steppers">
        <button aria-label="Increase $label" v-on:click="$(assign("String(Number($value) + 1)"))">▲</button>
        <button aria-label="Decrease $label" v-on:click="$(assign("String(Number($value) - 1)"))">▼</button>
      </div>
    </div>
    """
end

function ui()
    chart = plotly(:figure; frames=nothing, config=Symbol("{displayModeBar:false,responsive:true}"),
                   style="height:100%;width:100%")
    html = replace(read(joinpath(@__DIR__, "view.html"), String), "<!--chart-->"=>chart)
    html = replace(html, "<!--arrows-->"=>read(joinpath(@__DIR__, "arrows.html"), String))
    for (i, (key, label)) in enumerate((("xmin", "x minimum"), ("xmax", "x maximum"),
                                        ("ymin", "y minimum"), ("ymax", "y maximum")))
        html = replace(html, "<!--$key-->" => number_box(key, label, i - 1))
    end
    return replace(html, "<!--time-->" => number_box("time_input", "Final time"),
                   "<!--version-->" => APP_VERSION)
end

# Serve TeX escapes verbatim, outside the Julia template parser.
Genie.Router.route("/tikz.js") do
    Genie.Renderer.respond(read(joinpath(@__DIR__, "../tikz.js"), String), :javascript)
end

const page_layout = DEFAULT_LAYOUT(;
    title="PhasePortraitApp.jl $APP_VERSION", include_themes=false, footer="",
    meta=Dict("viewport"=>"width=device-width, initial-scale=1"),
    head_content=["<script src='tikz.js'></script>",
                  "<script>" * read(joinpath(@__DIR__, "../export.js"), String) * "</script>",
                  "<script>" * read(joinpath(@__DIR__, "../gestures.js"), String) * "</script>",
                  "<link rel='icon' href='data:,'><style>" *
                 read(joinpath(@__DIR__, "style.css"), String) * "</style>"])
@page("/", ui, model=Explorer, layout=page_layout)
Genie.up(parse(Int, get(ENV, "PORT", "3000")), get(ENV,"HOST","127.0.0.1"); async=false)
