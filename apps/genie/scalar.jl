# One independent editor and cache for each scalar view, per browser session.
Base.@kwdef mutable struct ScalarPanel
    timed::Bool
    system::PlanarSystem = scalar_system(first(timed ? TIME_EQUATIONS : PHASE_LINES).rhs, timed)
    title::String = first(timed ? TIME_EQUATIONS : PHASE_LINES).name
    bounds::NTuple{4,Float64} = timed ? (-6.,6.,-3.,3.) : (-2.,2.,-1.5,1.5)
    duration::Float64 = 12.
    cache::Cache = Cache()
    line::typeof(LineCache()) = LineCache()
end

function change_ode!(panel, action, value)
    if action == "example"
        examples = panel.timed ? TIME_EQUATIONS : PHASE_LINES
        i = tryparse(Int,value)
        i in eachindex(examples) || throw(ArgumentError("Choose an example."))
        panel.system = scalar_system(examples[i].rhs, panel.timed)
        panel.title = examples[i].name
    elseif action == "apply"
        system = scalar_system(value, panel.timed)
        for (i,name) in enumerate(system.names)
            j = findfirst(==(name), panel.system.names)
            isnothing(j) || (system.values[i] = panel.system.values[j])
        end
        panel.system = system
        panel.title = "Custom equation"
    end
end

function ode_figure(panel, data, opts)
    a,b,c,d = panel.bounds
    axis(lo, hi, label) = (; range=[lo,hi], title=(text=label,), fixedrange=true,
                            gridcolor="#e3ebf0", zerolinecolor="#8399aa")
    layout = (; xaxis=axis(a,b,panel.timed ? "t" : "x"),
              yaxis=axis(c,d,panel.timed ? "x" : "f(x)"),
              margin=(l=56,r=25,t=20,b=52), showlegend=false, plot_bgcolor=opts.paper,
              hovermode="closest", dragmode=false, autosize=true)
    return Dict{String,Any}("data"=>data,"layout"=>layout)
end

function line_figure(panel, opts, show_graph)
    p = Portrait(; system=panel.system, bounds=panel.bounds)
    line = phase_line!(panel.line,p)
    color = first(opts.orbits)
    data = Any[]
    show_graph && push!(data, (; trace(line.graph,opts.dx,2.5; dash="dash")..., name="f(x)"))
    push!(data, (; trace(line.orbits,color,3)..., name="Orbit"))
    # Each segment has an invisible tail and a single head at the future end.
    points = Point[pt for path in line.orbits for pt in path]
    arrow = (; symbol="arrow", angleref="previous", size=repeat([0,14],length(line.orbits)),
               color, line=(width=0,))
    push!(data, (; x=first.(points), y=last.(points), mode="markers", marker=arrow, name="Direction"))
    push!(data, (; x=first.(line.roots), y=last.(line.roots), mode="markers", name="Fixed point",
                 marker=(size=11,color=opts.classic ? "#bd315a" : opts.ink)))
    return ode_figure(panel,data,opts)
end

function time_figure(panel, p, seeds, opts, critical, inflection)
    s = layers!(panel.cache,p,seeds)
    data = Any[(; trace(s.field,opts.field,1.1)..., name="Direction field")]
    critical && push!(data, (; trace(s.dx,opts.dx,2; dash="longdash")..., name="x′ = 0"))
    inflection && push!(data, (; trace(s.dy,opts.dy,2; dash="dash")..., name="x″ = 0"))
    if p.trajectory && !isempty(seeds)
        series = visible_orbits(panel.cache, seeds, opts.orbits, opts.placement)
        orbit_traces!(data,series,seeds,p.bounds,opts)
    end
    message = trajectory_failed(p,s,length(seeds)) ? PhasePortraitApp.SOLVE_MESSAGE :
              p.trajectory && !isempty(panel.cache.truncated) ? "Showing a partial orbit." : ""
    return ode_figure(panel,data,opts), message
end
