using Genie, Stipple, Stipple.ReactiveTools, StipplePlotly
using PhasePortraitApp
include("../orbits.jl")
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

function direction_trace(path, bounds, color)
    indices = arrow_indices(path, bounds)
    # Plotly uses the preceding hidden marker to orient each visible arrow.
    points = Point[path[j] for i in indices for j in (i-1, i)]
    marker = (; symbol="arrow", angleref="previous", size=repeat([0, 14], length(indices)),
              color, line=(width=0,))
    return (; x=first.(points), y=last.(points), mode="markers", marker, name="Direction")
end

function orbit_traces!(data, series, markers, bounds)
    directions = Any[]
    for (path, color) in series
        push!(data, (; trace((path,), color, 2.6)..., name="Orbit"))
        push!(directions, direction_trace(path, bounds, color))
    end
    append!(data, directions)
    colors = [ORBIT_COLORS[mod1(i, length(ORBIT_COLORS))] for i in eachindex(markers)]
    push!(data, (; x=first.(markers), y=last.(markers), mode="markers", name="Start",
                 marker=(size=11, color=colors, line=(width=2, color="white"))))
end

function figure_for(s, p, seeds, cache)
    markers = p.trajectory ? seeds : Point[]
    equilibria = fixedpoints(p, cache)
    a,b,c,d = p.bounds
    data = Any[trace(s.field, "#89a7b6", 1.1), trace(s.dx, "#099384", 2; dash="dash"),
               trace(s.dy, "#dc762b", 2; dash="dash")]
    orbit_traces!(data, visible_orbits(cache, markers, ORBIT_COLORS), markers, p.bounds)
    push!(data, (; x=first.(equilibria), y=last.(equilibria), mode="markers", name="Fixed point",
                 marker=(symbol="diamond", size=12, color="#bd315a", line=(width=2, color="white"))))
    axis(lo, hi, name) = (; range=[lo,hi], title=(text=name,), fixedrange=true,
                           constrain="domain", gridcolor="#e3ebf0", zerolinecolor="#8399aa")
    layout = (; xaxis=axis(a,b,"x"),
              yaxis=(; axis(c,d,"y")..., scaleanchor=p.equal ? "x" : false),
              margin=(l=56,r=25,t=20,b=52), showlegend=false, hovermode=false,
              dragmode=false, autosize=true)
    return Dict{String,Any}("data"=>data, "layout"=>layout)
end

function diagram_figure(model, d, field, orbits, seeds)
    a, b, c, e = diagram_bounds(model)
    name = model.settings[model.sweep].name
    branch(path, name, color, size) =
        (; x=first.(path), y=last.(path), name, type="scatter", mode="markers", marker=(; color, size))
    data = Any[branch(d.stable, "Stable", "#087961", 4),
               branch(d.unstable, "Unstable", "#cc452c", 4),
               branch(d.inconclusive, "Inconclusive", "#7851aa", 9)]
    if !isempty(field)
        push!(data, (; trace(field, "#89a7b6", 1.1)..., name="Direction field", hoverinfo="skip"))
    end
    if !isempty(seeds)
        orbit_traces!(data, diagram_series(orbits, ORBIT_COLORS), seeds, diagram_bounds(model))
    end
    axis(lo, hi, label) = (; range=[lo,hi], title=(text=label,), fixedrange=true,
                             gridcolor="#e3ebf0", zerolinecolor="#8399aa")
    layout = (; xaxis=axis(a,b,name), yaxis=axis(c,e,"x"), margin=(l=56,r=25,t=20,b=52),
              showlegend=false, hovermode="closest", dragmode=false, autosize=true)
    return Dict{String,Any}("data"=>data, "layout"=>layout)
end

function diagram_fields(b)
    return [string.(collect(diagram_bounds(b))); [string(p.value) for p in b.settings]]
end

@app Explorer begin
    @in diagram_mode = false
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
        if action != "apply" || scalar.rhs != previous_rhs
            diagram_starts = Float64[]
        end
        scalar_error = ""
        scalar_rhs = scalar.rhs
        scalar_names = [p.name for p in scalar.settings]
        sweep_index = scalar.sweep
        scalar_inputs = diagram_fields(scalar)
        diagram_revision += 1
    end

    # Tag gestures with their originating view, even across a mode switch.
    @onchange view_request begin
        if length(view_request) == 6
            _, mode, kx, ky, dx, dy = view_request
            if mode == diagram_mode
                bounds = viewbounds(diagram_mode ? diagram_bounds(scalar) : accepted, kx, ky, dx, dy)
                if !isnothing(bounds)
                    if diagram_mode
                        scalar_inputs = [string.(collect(bounds)); scalar_inputs[5:end]]
                    else
                        axis_inputs = string.(collect(bounds))
                    end
                end
            end
            view_ack += 1
        end
    end

    @onchange isready, diagram_mode, diagram_revision, scalar_inputs, diagram_starts, diagram_density, diagram_field, diagram_trajectory begin
        isready && diagram_mode || return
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
        orbits = diagram_trajectory ? diagram_orbits!(scalar, seeds) : PhasePortraitApp.ScalarOrbit[]
        diagram_time = if isempty(orbits)
            ""
        elseif isfinite(last(orbits).duration)
            string(round(last(orbits).duration; sigdigits=4))
        else
            "—"
        end
        figure = diagram_figure(scalar, d, arrows, orbits, seeds)
    end

    @onchange isready, diagram_mode, revision, time_input, axis_inputs, starts, density, trajectory, field, nullclines, equal begin
        isready && !diagram_mode || return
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
                         trajectory, field, nullclines, equal)
        paths = layers!(memo, state, seeds)
        message = if isnothing(limits)
            PhasePortraitApp.BOUNDS_MESSAGE
        elseif isnothing(requested_time)
            PhasePortraitApp.TIME_MESSAGE
        elseif trajectory_failed(state, paths, length(seeds))
            PhasePortraitApp.SOLVE_MESSAGE
        else
            ""
        end
        figure = figure_for(paths, state, seeds, memo)
    end
end

# Navigation already coalesces input and waits for each acknowledgement.
# Stipple's default 300 ms debounce would add that delay to every round trip.
@debounce Explorer (view_request, diagram_mode, scalar_command, scalar_inputs, diagram_starts) 0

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
const selectSeed = e => {
  const point = coordinates(e)
  if (!point) return
  if (this.diagram_mode) {
    this.diagram_starts = [...(this.diagram_multiple ? this.diagram_starts : []), ...point]
  } else {
    this.starts = [...(this.multiple ? this.starts : []), ...point]
  }
}
// Plotly can synthesize a second click on devices with touch and a mouse.
chart.addEventListener('pointerdown', e => {
  if (e.pointerType !== 'touch' && e.isPrimary && e.button === 0) selectSeed(e)
}, true)
const plotRect = () => chart.querySelector('.nsewdrag')?.getBoundingClientRect()
// Plotly.react carries the old scaleanchor input ranges across figures.
// Recompute them from the new limits instead of expanding the zoomed axes.
this.$watch('figure', () => {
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
  this.view_request = [++sequence, Number(this.diagram_mode), ...pending]
  pending = null
}
this.$watch('view_ack', () => { busy = false; sendView() })
this.$watch('diagram_mode', () => { pending = null })
bindPlotGestures(chart, plotRect, () => !this.diagram_mode && this.equal, view => {
  pending = pending ? composeViews(pending, view) : view
  sendView()
}, selectSeed)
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
    for (i, (key, label)) in enumerate((("xmin", "x minimum"), ("xmax", "x maximum"),
                                        ("ymin", "y minimum"), ("ymax", "y maximum")))
        html = replace(html, "<!--$key-->" => number_box(key, label, i - 1))
    end
    return replace(html, "<!--time-->" => number_box("time_input", "Final time"),
                   "<!--version-->" => APP_VERSION)
end

const page_layout = DEFAULT_LAYOUT(;
    title="PhasePortraitApp.jl $APP_VERSION", include_themes=false, footer="",
    meta=Dict("viewport"=>"width=device-width, initial-scale=1"),
    head_content=["<script>" * read(joinpath(@__DIR__, "../gestures.js"), String) * "</script>",
                  "<link rel='icon' href='data:,'><style>" *
                 read(joinpath(@__DIR__, "style.css"), String) * "</style>"])
@page("/", ui, model=Explorer, layout=page_layout)
Genie.up(parse(Int, get(ENV, "PORT", "3000")), get(ENV,"HOST","127.0.0.1"); async=false)
