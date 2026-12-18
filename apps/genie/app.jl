using Genie, Stipple, Stipple.ReactiveTools, StipplePlotly
using PhasePortraitApp

function trace(paths, color, width)
    x, y = Union{Nothing,Float64}[], Union{Nothing,Float64}[]
    for path in paths
        for (a,b) in path
            push!(x, a)
            push!(y, b)
        end
        push!(x, nothing)
        push!(y, nothing)
    end
    return (; x, y, type="scatter", mode="lines", line=(; color, width))
end

function figure_for(s, p)
    a,b,c,d = p.bounds
    data = Any[trace(s.field, "#89a7b6", 1.1), trace(s.dx, "#099384", 2),
               trace(s.dy, "#dc762b", 2), trace(s.orbit, "#3f48be", 2.6),
               (; x=p.trajectory ? [p.seed[1]] : Float64[],
                  y=p.trajectory ? [p.seed[2]] : Float64[], mode="markers",
                  marker=(size=11, color="#242565", line=(width=2, color="white")))]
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
    @in seed = [2.,0.]
    @in trajectory = true
    @in field = true
    @in nullclines = true
    @in equal = true
    @out message = ""
    @out figure = Dict{String,Any}("data"=>Any[], "layout"=>Dict())

    @onchange isready, damping, time_input, xmin, xmax, ymin, ymax, seed, trajectory, field, nullclines, equal begin
        isready || return
        if !validseed(seed)
            message = PhasePortraitApp.SEED_MESSAGE
            return
        end
        0 <= damping <= 5 || return
        limits = parsebounds((xmin, xmax, ymin, ymax))
        if !isnothing(limits)
            accepted = limits
        end
        requested_time = parse_final_time(time_input)
        if !isnothing(requested_time)
            duration = requested_time
        end
        state = Portrait(; λ=damping, final_time=duration, bounds=accepted, seed=Tuple(seed),
                         trajectory, field, nullclines, equal)
        paths = layers!(memo, state)
        message = if isnothing(limits)
            PhasePortraitApp.BOUNDS_MESSAGE
        elseif isnothing(requested_time)
            PhasePortraitApp.TIME_MESSAGE
        elseif trajectory_failed(state, paths)
            PhasePortraitApp.SOLVE_MESSAGE
        else
            ""
        end
        figure = figure_for(paths, state)
    end
end

# Plotly's point-click event snaps to traces. Map the plot background instead.
@mounted Explorer raw"""
document.querySelector('#chart').addEventListener('click', e => {
  const g = e.currentTarget.querySelector('.js-plotly-plot')
  if (!g?._fullLayout) return
  const {xaxis:x, yaxis:y} = g._fullLayout
  const box = g.getBoundingClientRect()
  const u = e.clientX - box.left - x._offset
  const v = e.clientY - box.top - y._offset
  if (u>=0 && u<=x._length && v>=0 && v<=y._length)
    this.seed = [x.p2d(u), y.p2d(v)]
})
"""

function ui()
    chart = plotly(:figure; frames=nothing, config=Symbol("{displayModeBar:false,responsive:true}"),
                   style="height:100%;width:100%")
    return replace(read(joinpath(@__DIR__, "view.html"), String), "<!--chart-->"=>chart)
end

const page_layout = DEFAULT_LAYOUT(;
    title="Phase portrait · Van der Pol", include_themes=false, footer="",
    meta=Dict("viewport"=>"width=device-width, initial-scale=1"),
    head_content=["<link rel='icon' href='data:,'><style>" *
                 read(joinpath(@__DIR__, "style.css"), String) * "</style>"])
@page("/", ui, model=Explorer, layout=page_layout)
Genie.up(parse(Int, get(ENV, "PORT", "3000")), get(ENV,"HOST","127.0.0.1"); async=false)
