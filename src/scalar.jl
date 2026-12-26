export scalar_system, phase_line!, LineCache, time_levels, PHASE_LINES, TIME_EQUATIONS

const PHASE_LINES = [
    (name="Bistable cubic", rhs="a*x-x^3"),
    (name="Logistic growth", rhs="r*x*(1-x/K)"),
    (name="Semistable equilibrium", rhs="(x-a)^2"),
    (name="Periodic equilibria", rhs="sin(π*x)"),
]
const TIME_EQUATIONS = [
    (name="Periodic forcing", rhs="sin(t)-a*x"),
    (name="Linear ramp", rhs="t-x"),
    (name="Seasonal growth", rhs="(1+a*sin(t))*x*(1-x/K)"),
    (name="Moving equilibria", rhs="t-x^2"),
]

"""Parse x′ = f(x) or lift x′ = f(t,x) to the planar field (1,f)."""
function scalar_system(rhs::String, timed::Bool=false)
    names = String[]
    term = parse_equation(rhs, names, timed ? :time : :line)
    first = Term(:literal, timed ? 1. : 0., 0, Term[])
    return PlanarSystem((timed ? "1" : "0", rhs), (first, term), names, ones(length(names)), timed)
end

# Propagate values and directional derivatives together in one tree traversal.
# The seed (1,f) gives f_t + f_x*f without choosing a differentiation step.
function along(t, u, x, values, f)::Point
    op = t.op
    op == :x && return (u, 1.)
    op == :y && return (x, f)
    op == :literal && return (t.number, 0.)
    op == :parameter && return (values[t.index], 0.)
    a,da = along(t.args[1], u, x, values, f)
    if length(t.args) == 2
        b,db = along(t.args[2], u, x, values, f)
        op == :+ && return (a+b, da+db)
        op == :- && return (a-b, da-db)
        op == :* && return (a*b, da*b+a*db)
        op == :/ && return (a/b, (da-(a/b)*db)/b)
        a < 0 && !isinteger(b) && return (NaN,NaN)
        y = a^b
        if iszero(db)
            return (y, iszero(b) ? 0. : b*a^(b-1)*da)
        end
        return (y, a > 0 ? y*(db*log(a) + b*da/a) : NaN)
    end
    op == :- && return (-a, -da)
    op == :abs && return (abs(a), iszero(a) ? NaN : sign(a)*da)
    if op == :sqrt
        y = a >= 0 ? sqrt(a) : NaN
        return (y, a > 0 ? da/(2y) : NaN)
    end
    op == :log && return a > 0 ? (log(a), da/a) : (NaN,NaN)
    if op == :exp
        y = exp(a)
        return (y, y*da)
    elseif op == :tanh
        y = tanh(a)
        return (y, (1-y^2)*da)
    end
    isfinite(a) || return (NaN,NaN)
    op == :sin && return (sin(a), cos(a)*da)
    op == :cos && return (cos(a), -sin(a)*da)
    return (tan(a), da/cos(a)^2)
end

"""Return x′ and x″ at (t,x) in the time-dependent view."""
function time_levels(system, t, x)
    term = system.terms[2]
    f = evaluate(term, t, x, system.values)
    return (f, isfinite(f) ? along(term, t, x, system.values, f)[2] : NaN)
end

struct PhaseLine
    graph::Vector{Path}
    roots::Path
    orbits::Vector{Path}
end

LineCache() = Slot{Tuple{ModelKey,Point},PhaseLine}(nothing, PhaseLine(Path[],Point[],Path[]))

# Minimize |f| on a bracket of a local minimum. This also catches isolated
# even-multiplicity zeros that a sign-change search alone cannot detect.
function touching_root(f, a, b)
    for _ in 1:80
        l, r = a + (b-a)/3, b - (b-a)/3
        if abs(f(l)) < abs(f(r))
            b = r
        else
            a = l
        end
    end
    return a + (b-a)/2
end

function phase_line(p)
    a,b = p.bounds
    f(x) = evaluate(p.system.terms[2], x, 0., p.system.values)
    xs = range(a,b; length=1025)
    ys = map(f, xs)
    # Account for roundoff in endpoint evaluations such as sin(2π).
    for (i,j) in ((1,2),(length(xs),length(xs)-1))
        isfinite(ys[j]) && abs(ys[i]) < 1e-12*abs(ys[j]) && (ys[i] = 0.)
    end
    graph, roots, orbits = Path[], Point[], Path[]
    path = Point[]
    function finish!()
        isempty(path) && return
        push!(graph, copy(path))
        empty!(path)
    end
    for i in eachindex(xs)
        x,y = xs[i],ys[i]
        if !isfinite(y)
            finish!()
            continue
        end
        if i > 1 && isfinite(ys[i-1]) && !iszero(y) && !iszero(ys[i-1]) &&
           signbit(y) != signbit(ys[i-1])
            lo, hi = xs[i-1], x
            for _ in 1:60
                mid = lo + (hi-lo)/2
                if signbit(f(mid)) == signbit(y)
                    hi = mid
                else
                    lo = mid
                end
            end
            root = lo + (hi-lo)/2
            if abs(f(root)) <= 1e-8 * max(abs(y),abs(ys[i-1]))
                push!(roots, (root,0.))
            else
                finish!() # Discontinuity, not an equilibrium.
            end
        end
        if iszero(y)
            if (i == 1 || !iszero(ys[i-1])) && (i == length(xs) || !iszero(ys[i+1]))
                push!(roots, (x,0.))
            end
        elseif 1 < i < length(xs)
            l,r = ys[i-1],ys[i+1]
            if isfinite(l) && isfinite(r) && signbit(l) == signbit(y) == signbit(r) &&
               abs(l) > abs(y) <= abs(r)
                root = touching_root(f, xs[i-1], xs[i+1])
                abs(f(root)) <= 1e-9*max(abs(l),abs(r)) && push!(roots,(root,0.))
            end
        end
        push!(path,(x,y))
    end
    finish!()

    # In one dimension a regular orbit fills its entire interval. Its sign
    # orders the two ends in physical time, including in the exterior intervals.
    k = 1
    for curve in graph
        left, right = first(curve)[1], last(curve)[1]
        while k <= length(roots) && roots[k][1] < left
            k += 1
        end
        while left < right
            at_root = k <= length(roots) && roots[k][1] <= right
            stop = at_root ? roots[k][1] : right
            gap = min(0.025*(b-a), 0.15*(stop-left))
            start, tip = left+gap, stop-gap
            speed = f(left + (stop-left)/2)
            if left < start < tip < stop && isfinite(speed) && !iszero(speed)
                push!(orbits, speed > 0 ? [(start,0.),(tip,0.)] : [(tip,0.),(start,0.)])
            end
            left = stop
            at_root && (k += 1)
        end
    end
    return PhaseLine(graph, roots, orbits)
end

function phase_line!(cache, p)
    validbounds(p.bounds) || throw(ArgumentError(BOUNDS_MESSAGE))
    all(isfinite, p.system.values) || throw(ArgumentError("Parameter must be finite"))
    return cached!(cache, (modelkey(p), (p.bounds[1],p.bounds[2])), phase_line, p)
end

# A level of one sign (such as f=t²) can touch zero without crossing it.
# Trace isolated minima on successive parallel slices. Try the other axis
# for vertical branches. Do not draw a line for an identically zero region.
function touching_levels(system, xs, ys, values, component)
    paths = Path[]
    for vertical in (false,true)
        outer, inner = vertical ? (ys,xs) : (xs,ys)
        previous = Int[]
        trials = 0
        for (i,u) in enumerate(outer)
            current = Int[]
            point(z) = vertical ? (z,u) : (u,z)
            value(z) = vertical ? time_levels(system,z,u)[component] : time_levels(system,u,z)[component]
            sample(j) = abs(vertical ? values[j,i] : values[i,j])
            for j in eachindex(inner)
                y = sample(j)
                l = j == 1 ? Inf : sample(j-1)
                r = j == length(inner) ? Inf : sample(j+1)
                if iszero(y) && l > 0 && r > 0
                    z = inner[j]
                elseif isfinite(l) && isfinite(r) && l > y <= r
                    trials += 1
                    trials > 2048 && break
                    z = touching_root(value, inner[j-1], inner[j+1])
                    abs(value(z)) <= 1e-9*max(l,r) || continue
                else
                    continue
                end
                idx = 0
                distance = 3 * step(inner)
                for (pos,k) in enumerate(previous)
                    delta = abs(last(paths[k])[vertical ? 1 : 2]-z)
                    if delta <= distance
                        idx, distance = pos, delta
                    end
                end
                if idx == 0
                    push!(paths, Point[point(z)])
                    push!(current,length(paths))
                else
                    k = previous[idx]
                    deleteat!(previous,idx)
                    push!(paths[k],point(z))
                    push!(current,k)
                end
            end
            previous = current
        end
        filter!(path -> length(path)>1, paths)
        isempty(paths) || break
    end
    return paths
end

function time_contours(system, xs, ys, values, component)
    lo, hi = Inf, -Inf
    for i in eachindex(values)
        v = values[i]
        if isfinite(v)
            lo, hi = min(lo,v), max(hi,v)
        else
            values[i] = NaN
        end
    end
    lo < hi || return Path[]
    if lo >= 0 || hi <= 0
        return touching_levels(system,xs,ys,values,component)
    end
    values ./= max(abs(lo),abs(hi))
    level = Contour.contour(xs,ys,values,0.)
    paths = Path[]
    for line in Contour.lines(level)
        path = Point[]
        for point in zip(Contour.coordinates(line)...)
            if validseed(point)
                push!(path, point)
            else
                length(path) > 1 && push!(paths,path)
                path = Point[]
            end
        end
        length(path) > 1 && push!(paths,path)
    end
    return paths
end
