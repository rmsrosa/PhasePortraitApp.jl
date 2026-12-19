export BIFURCATIONS, Bifurcation, diagram!, diagram_bounds, set_diagram!, select_sweep!

const BIFURCATIONS = [
    (name="Supercritical pitchfork", rhs="λ*x-x^3"),
    (name="Saddle-node", rhs="λ-x^2"),
    (name="Transcritical", rhs="λ*x-x^2"),
    (name="Subcritical pitchfork", rhs="λ*x+x^3"),
    (name="Imperfect pitchfork", rhs="λ*x-x^3+a"),
]

struct Diagram
    stable::Path
    unstable::Path
    inconclusive::Path
    truncated::Bool
end

const DiagramKey = Tuple{Int,Bounds,Vector{Float64}}

"""A scalar equation, one swept parameter and a bounded, per-equation cache."""
mutable struct Bifurcation
    rhs::String
    term::Term
    settings::Vector{Parameter}
    sweep::Int
    xlimits::Point
    cache::Slot{DiagramKey,Diagram}
end

function has_y(t)
    t.op == :y && return true
    for child in t.args
        has_y(child) && return true
    end
    return false
end

function Bifurcation(rhs::String=first(BIFURCATIONS).rhs, previous=nothing)
    names = String[]
    term = parse_equation(rhs, names)
    has_y(term) && throw(ArgumentError("Use x and parameters only, without y."))
    isempty(names) && throw(ArgumentError("Include a parameter to sweep."))
    settings = Parameter[]
    sweep = 1
    for (i, name) in enumerate(names)
        initial = rhs == last(BIFURCATIONS).rhs && name == "a" ? 0.25 : 1.0
        p = Parameter(name, initial, -2., 2.)
        if !isnothing(previous)
            for old in previous.settings
                old.name == name && (p = old)
            end
            name == previous.settings[previous.sweep].name && (sweep = i)
        end
        push!(settings, p)
    end
    limits = isnothing(previous) ? (-2., 2.) : previous.xlimits
    cache = Slot{DiagramKey,Diagram}(nothing, Diagram(Point[], Point[], Point[], false))
    return Bifurcation(rhs, term, settings, sweep, limits, cache)
end

function diagram_bounds(b)
    p = b.settings[b.sweep]
    return (p.lo, p.hi, b.xlimits...)
end

function select_sweep!(b, index)
    index in eachindex(b.settings) || throw(ArgumentError("Choose a parameter."))
    b.sweep = index
    return b
end

"""Commit the four limits and fixed values together. The swept value is ignored."""
function set_diagram!(b, bounds, values)
    validbounds(bounds) || return false
    length(values) == length(b.settings) || return false
    for i in eachindex(values)
        i == b.sweep || isfinite(values[i]) || return false
    end
    for (i, p) in enumerate(b.settings)
        b.settings[i] = i == b.sweep ? Parameter(p.name, p.value, bounds[1], bounds[2]) :
                                       Parameter(p.name, values[i], p.lo, p.hi)
    end
    b.xlimits = (bounds[3], bounds[4])
    return true
end

# The scratch parameter vector belongs to one computation, never to the viewer.
function scalar(b, values, p, x)
    values[b.sweep] = p
    return evaluate(b.term, x, 0., values)
end

# Sample both orientations so that steep folds and horizontal branches have
# comparable on-screen resolution. Reject sign changes across poles by residual.
function crossing(b, values, p, x, q, y, lo, hi)
    # Check against the first midpoint as well as the endpoints. An endpoint
    # can be arbitrarily close to a pole or to a root on a grid line.
    tolerance = 1e-9 * max(abs(lo), abs(hi))
    for i in 1:40
        u, v = p + (q-p)/2, x + (y-x)/2
        value = scalar(b, values, u, v)
        isfinite(value) || return nothing
        i == 1 && (tolerance = min(tolerance, 1e-8 * abs(value)))
        abs(value) <= tolerance && return (u, v)
        if signbit(value) == signbit(lo)
            p, x, lo = u, v, value
        else
            q, y = u, v
        end
    end
    return nothing
end

# A well-resolved, nonzero local slope has a consistent sign on both sides.
# Compare two step sizes to flag flat roots such as x^3 at the pitchfork.
function classify!(paths, b, values, p, x, h)
    a = scalar(b, values, p, x-h)
    c = scalar(b, values, p, x+h)
    slope = c-a
    fine = 2 * (scalar(b, values, p, x+h/2) - scalar(b, values, p, x-h/2))
    if !isfinite(slope) || !isfinite(fine) || abs(fine) <= 4 * abs(fine-slope) ||
       signbit(a) == signbit(c)
        push!(paths.inconclusive, (p, x))
    elseif slope < 0
        push!(paths.stable, (p, x))
    else
        push!(paths.unstable, (p, x))
    end
end

# A repeated root may touch zero without a sign change on either grid axis.
# Refine local minima of |f| in the state direction and check their residual.
function tangency(b, values, p, l, r, scale)
    for _ in 1:36
        d = (r-l)/3
        if abs(scalar(b, values, p, l+d)) < abs(scalar(b, values, p, r-d))
            r -= d
        else
            l += d
        end
    end
    x = l + (r-l)/2
    return abs(scalar(b, values, p, x)) <= 1e-9 * scale ? x : nothing
end

function sample_diagram(b)
    a, c, lo, hi = diagram_bounds(b)
    values = [p.value for p in b.settings]
    n = 400
    ps = range(a, c; length=n+1)
    xs = range(lo, hi; length=n+1)
    h = (hi-lo)*1e-5
    last_column = fill(NaN, n+1)
    paths = Diagram(Point[], Point[], Point[], false)
    for (i, p) in enumerate(ps)
        previous = below = NaN
        for (j, x) in enumerate(xs)
            f = scalar(b, values, p, x)
            left = last_column[j]
            last_column[j] = f
            if isfinite(f)
                if iszero(f)
                    # Do not fill identically zero regions with markers.
                    if (isfinite(below) && !iszero(below)) || (isfinite(left) && !iszero(left)) ||
                       (j < n+1 && !iszero(scalar(b, values, p, xs[j+1]))) ||
                       (i < n+1 && !iszero(scalar(b, values, ps[i+1], x)))
                        classify!(paths, b, values, p, x, h)
                    end
                else
                    if isfinite(previous) && 0 < abs(below) <= abs(previous) && abs(below) < abs(f) &&
                       signbit(previous) == signbit(below) == signbit(f)
                        rootx = tangency(b, values, p, xs[j-2], x, min(abs(previous), abs(f)))
                        isnothing(rootx) || classify!(paths, b, values, p, rootx, h)
                    end
                    if isfinite(below) && !iszero(below) && signbit(f) != signbit(below)
                        root = crossing(b, values, p, xs[j-1], p, x, below, f)
                        isnothing(root) || classify!(paths, b, values, root..., h)
                    end
                    if isfinite(left) && !iszero(left) && signbit(f) != signbit(left)
                        root = crossing(b, values, ps[i-1], x, p, x, left, f)
                        isnothing(root) || classify!(paths, b, values, root..., h)
                    end
                end
            end
            previous, below = below, f
            if length(paths.stable) + length(paths.unstable) + length(paths.inconclusive) >= 6000
                return Diagram(paths.stable, paths.unstable, paths.inconclusive, true)
            end
        end
    end
    return paths
end

"""Read-only equilibrium samples in (swept parameter, x) coordinates."""
function diagram!(b)
    key = (b.sweep, diagram_bounds(b), [p.value for p in b.settings])
    return cached!(b.cache, key, sample_diagram, b)
end
