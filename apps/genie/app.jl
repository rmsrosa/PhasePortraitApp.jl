using Genie, Stipple, Stipple.ReactiveTools, StipplePlotly
using PhasePortraitApp
include("../orbits.jl")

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

function figure_for(s, p, seeds, cache)
    markers = p.trajectory ? seeds : Point[]
    equilibria = fixedpoints(p)
    a,b,c,d = p.bounds
    data = Any[trace(s.field, "#89a7b6", 1.1), trace(s.dx, "#099384", 2; dash="dash"),
               trace(s.dy, "#dc762b", 2; dash="dash")]
    directions = Any[]
    for (path, color) in visible_orbits(cache, markers, ORBIT_COLORS)
        push!(data, (; trace((path,), color, 2.6)..., name="Orbit"))
        push!(directions, direction_trace(path, p.bounds, color))
    end
    append!(data, directions)
    colors = [ORBIT_COLORS[mod1(i, length(ORBIT_COLORS))] for i in eachindex(markers)]
    push!(data, (; x=first.(markers), y=last.(markers), mode="markers", name="Start",
                 marker=(size=11, color=colors, line=(width=2, color="white"))),
          (; x=first.(equilibria), y=last.(equilibria), mode="markers", name="Fixed point",
             marker=(symbol="diamond", size=12, color="#bd315a", line=(width=2, color="white"))))
    axis(lo, hi, name) = (; range=[lo,hi], title=(text=name,), fixedrange=true,
                           constrain="domain", gridcolor="#e3ebf0", zerolinecolor="#8399aa")
    layout = (; xaxis=axis(a,b,"x"),
              yaxis=(; axis(c,d,"y")..., scaleanchor=p.equal ? "x" : false),
              margin=(l=56,r=25,t=20,b=52), showlegend=false, hovermode=false,
              dragmode=false, autosize=true)
    return Dict{String,Any}("data"=>data, "layout"=>layout)
end

@app Explorer begin
    @private memo = Cache()
    @in damping = 1.0
    @private accepted = Portrait().bounds
    @private duration = Portrait().final_time
    @in time_input = string(Portrait().final_time)
    @in xmin = "-3"
    @in xmax = "3"
    @in ymin = "-4"
    @in ymax = "4"
    @in starts = [2.,0.]
    @in multiple = false
    @in density = Portrait().density
    @in lmin = "0"
    @in lmax = "5"
    @out slider_limits = [0.,5.]
    @in trajectory = true
    @in field = true
    @in nullclines = true
    @in equal = true
    @out message = ""
    @out figure = Dict{String,Any}("data"=>Any[], "layout"=>Dict())

    @onchange isready, damping, time_input, xmin, xmax, ymin, ymax, starts, density, lmin, lmax, trajectory, field, nullclines, equal begin
        isready || return
        if !iseven(length(starts)) || !all(isfinite, starts)
            message = PhasePortraitApp.SEED_MESSAGE
            return
        end
        seeds = Point[(starts[i], starts[i+1]) for i in 1:2:length(starts)]
        density in DENSITIES && isfinite(damping) || return
        span = parse_limits(lmin, lmax)
        if !isnothing(span) && Tuple(slider_limits) != span
            slider_limits = collect(span)
        end
        effective = clamp(damping, slider_limits...)
        if damping != effective
            damping = effective
        end
        limits = parsebounds((xmin, xmax, ymin, ymax))
        if !isnothing(limits)
            accepted = limits
        end
        requested_time = parse_final_time(time_input)
        if !isnothing(requested_time)
            duration = requested_time
        end
        state = Portrait(; λ=effective, final_time=duration, bounds=accepted, density,
                         trajectory, field, nullclines, equal)
        paths = layers!(memo, state, seeds)
        message = if isnothing(limits)
            PhasePortraitApp.BOUNDS_MESSAGE
        elseif isnothing(span)
            "Use finite, increasing λ limits with a finite span."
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

# Plotly's point-click event snaps to traces. Map the plot background instead.
@mounted Explorer raw"""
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
chart.addEventListener('click', e => {
  const point = coordinates(e)
  if (point) this.starts = [...(this.multiple ? this.starts : []), ...point]
})
document.addEventListener('pointermove', e => {
  const point = coordinates(e)
  cursor.textContent = point ? point.map(x => Number(x.toPrecision(4))).join(', ') : ' , '
})
document.addEventListener('pointerleave', () => { cursor.textContent = ' , ' })
"""

function number_box(key, label)
    return """
    <div class="number-box">
      <input id="$key" aria-label="$label" type="number" step="any" :value="$key"
             v-on:change="e => $key = e.target.value">
      <div class="steppers">
        <button aria-label="Increase $label" v-on:click="$key = String(Number($key) + 1)">▲</button>
        <button aria-label="Decrease $label" v-on:click="$key = String(Number($key) - 1)">▼</button>
      </div>
    </div>
    """
end

function ui()
    chart = plotly(:figure; frames=nothing, config=Symbol("{displayModeBar:false,responsive:true}"),
                   style="height:100%;width:100%")
    html = replace(read(joinpath(@__DIR__, "view.html"), String), "<!--chart-->"=>chart)
    for (key, name) in (("l", "λ"), ("x", "x"), ("y", "y"))
        for (side, label) in (("min", "minimum"), ("max", "maximum"))
            html = replace(html, "<!--$key$side-->" => number_box(key * side, "$name $label"))
        end
    end
    return replace(html, "<!--time-->" => number_box("time_input", "Final time"))
end

const page_layout = DEFAULT_LAYOUT(;
    title="Phase portrait · Van der Pol", include_themes=false, footer="",
    meta=Dict("viewport"=>"width=device-width, initial-scale=1"),
    head_content=["<link rel='icon' href='data:,'><style>" *
                 read(joinpath(@__DIR__, "style.css"), String) * "</style>"])
@page("/", ui, model=Explorer, layout=page_layout)
Genie.up(parse(Int, get(ENV, "PORT", "3000")), get(ENV,"HOST","127.0.0.1"); async=false)
