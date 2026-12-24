export BIFURCATIONS, Bifurcation, diagram!, diagram_bounds, set_diagram!, select_sweep!

export diagram_field!, diagram_orbits!, branches!, diagram_slice!

const QUORUM_RHS = "ρ*(a+x^2/(1+x^2))-x"
const INFINITY_RHS = "λ*x^3-x"
const IMPERFECT_RHS = "λ*x-x^3+a"

const BIFURCATIONS = [
    (name="Supercritical pitchfork", rhs="λ*x-x^3"),
    (name="Saddle-node", rhs="λ-x^2"),
    (name="Transcritical", rhs="λ*x-x^2"),
    (name="Subcritical pitchfork", rhs="λ*x+x^3"),
    (name="Pitchfork with hysteresis", rhs="λ*x+x^3-x^5"),
    (name="Imperfect pitchfork", rhs=IMPERFECT_RHS),
    (name="Quorum sensing", rhs=QUORUM_RHS),
    (name="Bifurcation from infinity", rhs=INFINITY_RHS),
]

struct Diagram
    stable::Path
    unstable::Path
    inconclusive::Path
    truncated::Bool
end

const DiagramKey = Tuple{Int,Bounds,Vector{Float64}}

struct ScalarOrbit
    path::Path
    duration::Float64
end

struct Branches
    stable::Vector{Path}
    unstable::Vector{Path}
end

struct CriticalPoint
    point::Point
    kind::Symbol
end

const EventSlot = Slot{DiagramKey,Vector{CriticalPoint}}
const BranchSlot = Slot{DiagramKey,Branches}
const SliceSlot = Slot{Tuple{DiagramKey,Float64},Diagram}
const FieldSlot = Slot{Tuple{DiagramKey,Int},Vector{Path}}
const OrbitSlot = Slot{Tuple{DiagramKey,Path,Symbol},Vector{ScalarOrbit}}

"""A scalar equation, one swept parameter and a bounded, per-equation cache."""
mutable struct Bifurcation
    rhs::String
    term::Term
    settings::Vector{Parameter}
    sweep::Int
    xlimits::Point
    cache::Slot{DiagramKey,Diagram}
    field::FieldSlot
    orbits::OrbitSlot
    branches::BranchSlot
    slice::SliceSlot
    events::EventSlot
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
        if rhs == QUORUM_RHS
            p = Parameter(name, name == "a" ? 0.05 : 1.0, 0., 3.)
        else
            initial = rhs == IMPERFECT_RHS && name == "a" ? 0.25 : 1.0
            p = Parameter(name, initial, -2., 2.)
        end
        if !isnothing(previous)
            for old in previous.settings
                old.name == name && (p = old)
            end
            name == previous.settings[previous.sweep].name && (sweep = i)
        end
        push!(settings, p)
    end
    limits = isnothing(previous) ? (-2., 2.) : previous.xlimits
    if isnothing(previous)
        rhs == QUORUM_RHS && (limits = (0., 3.))
        rhs == INFINITY_RHS && (limits = (-6., 6.))
    end
    cache = Slot{DiagramKey,Diagram}(nothing, Diagram(Point[], Point[], Point[], false))
    return Bifurcation(rhs, term, settings, sweep, limits, cache,
                       FieldSlot(nothing, Path[]), OrbitSlot(nothing, ScalarOrbit[]),
                       BranchSlot(nothing, Branches(Path[],Path[])),
                       SliceSlot(nothing, Diagram(Point[],Point[],Point[],false)),
                       EventSlot(nothing, CriticalPoint[]))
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

const DIAGRAM_CELLS = 400

function sample_diagram(b, slice=nothing)
    a, c, lo, hi = diagram_bounds(b)
    values = [p.value for p in b.settings]
    n = DIAGRAM_CELLS
    ps = isnothing(slice) ? range(a, c; length=n+1) : range(slice, slice; length=1)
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
                       (i < length(ps) && !iszero(scalar(b, values, ps[i+1], x)))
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

diagram_key(b) = (b.sweep, diagram_bounds(b), [p.value for p in b.settings])

"""Read-only equilibrium samples in (swept parameter, x) coordinates."""
function diagram!(b)
    return cached!(b.cache, diagram_key(b), sample_diagram, b)
end

"""Normalized (0, f) arrows, with heads scaled separately on each axis."""
function diagram_field!(b, density)
    density in DENSITIES || throw(ArgumentError("Invalid grid density"))
    key = (diagram_key(b), density)
    key == b.field.key && return b.field.value
    a, c, lo, hi = diagram_bounds(b)
    n = density + 1
    width, height = (c-a)/(9n), (hi-lo)/(3n)
    values = [p.value for p in b.settings]
    arrows = Path[]
    for p in range(a, c; length=n+1)[2:end-1], x in range(lo, hi; length=n+1)[2:end-1]
        f = scalar(b, values, p, x)
        isfinite(f) && !iszero(f) || continue
        h = copysign(height, f)
        # Avoid arrows that point through equilibria or undefined regions.
        left = scalar(b, values, p, x-h)
        right = scalar(b, values, p, x+h)
        isfinite(left) && isfinite(right) && sign(left) == sign(f) == sign(right) || continue
        tip = (p, x+h)
        push!(arrows, [(p, x-h), tip, (p-width, x+0.4h), tip, (p+width, x+0.4h)])
    end
    b.field.key = key
    b.field.value = arrows
    return arrows
end

# At constant p each half-orbit is monotone up to the first zero of f.
# Scan the clicked slice itself, including zeros without a sign change.
function flow_limit(b, values, p, x, f, edge)
    previous = below = abs(f)
    start = last = x
    for i in 1:1024
        y = i == 1024 ? edge : x + (edge-x)*(i/1024)
        g = scalar(b, values, p, y)
        isfinite(g) || return (last, true)
        iszero(g) && return (y, true)
        if signbit(g) != signbit(f)
            root = crossing(b, values, p, last, p, y, below * sign(f), g)
            return (isnothing(root) ? last : root[2], true)
        end
        if below <= previous && below < abs(g)
            root = tangency(b, values, p, min(start,y), max(start,y), min(previous,abs(g)))
            isnothing(root) || return (root, true)
        end
        previous, below = below, abs(g)
        start, last = last, y
    end
    return (edge, false)
end

# Integrate dt = dx/f along the straight segment. Cluster panels at both
# ends to resolve slow motion near an unstable start or attracting endpoint.
function travel_time(b, values, p, x, stop)
    t = 0.
    left = x
    for i in 1:512
        u = i/512
        right = x + (stop-x)*(u*u*(3-2u))
        dx = right-left
        if !iszero(dx)
            f = scalar(b, values, p, left+dx/2)
            isfinite(f) && !iszero(f) && signbit(f) == signbit(dx) || return NaN
            t += dx/f
        end
        left = right
    end
    return t
end

function scalar_half(b, values, seed, backward)
    p, x = seed
    a, c, lo, hi = diagram_bounds(b)
    a <= p <= c || return ScalarOrbit(Point[], NaN)
    f = scalar(b, values, p, x)
    isfinite(f) || return ScalarOrbit([seed], NaN)
    iszero(f) && return ScalarOrbit([seed], 0.)
    speed = backward ? -f : f
    edge = speed > 0 ? hi : lo
    distance = edge-x
    isfinite(distance) && sign(distance) == sign(speed) || return ScalarOrbit([seed], 0.)
    limit, barrier = flow_limit(b, values, p, x, f, edge)
    gap = barrier ? min(0.015*(hi-lo), abs(limit-x)/4) : 0.
    stop = limit - copysign(gap, speed)
    t = backward ? travel_time(b, values, p, stop, x) : travel_time(b, values, p, x, stop)
    isnan(t) && return ScalarOrbit([seed], NaN)
    # Uniform spatial samples let the portrait renderer space its arrows
    # independently of the speed. Only sample the visible part after a pan.
    start = clamp(x, lo, hi)
    path = Point[]
    if lo <= stop <= hi && start != stop
        for y in range(start, stop; length=41)
            push!(path, (p, y))
        end
    end
    backward && reverse!(path)
    return ScalarOrbit(path, t)
end

function scalar_orbit(b, values, seed, direction)
    direction == :forward && return scalar_half(b, values, seed, false)
    past = scalar_half(b, values, seed, true)
    direction == :backward && return past
    future = scalar_half(b, values, seed, false)
    path = past.path
    if !isempty(path) && !isempty(future.path) && last(path) == first(future.path)
        pop!(path)
    end
    append!(path, future.path)
    return ScalarOrbit(path, past.duration + future.duration)
end

"""Orbits at fixed swept parameters, ordered by increasing physical time."""
function diagram_orbits!(b, seeds::Path, direction=:forward)
    direction in DIRECTIONS || throw(ArgumentError("Invalid integration direction"))
    all(validseed, seeds) || throw(ArgumentError(SEED_MESSAGE))
    key = diagram_key(b)
    old = b.orbits.key
    same = !isnothing(old) && old[1] == key && old[3] == direction
    if same && old[2] == seeds
        return b.orbits.value
    end
    values = [p.value for p in b.settings]
    orbits = ScalarOrbit[]
    for (i, seed) in enumerate(seeds)
        if same && i <= length(old[2]) && old[2][i] == seed
            push!(orbits, b.orbits.value[i])
        else
            push!(orbits, scalar_orbit(b, values, seed, direction))
        end
    end
    b.orbits.key = (key, copy(seeds), direction)
    b.orbits.value = orbits
    return orbits
end

"""Compute the actual scalar equilibria at one parameter, independent of plot columns."""
function diagram_slice!(b, p::Float64)
    a, c, _, _ = diagram_bounds(b)
    a <= p <= c || throw(ArgumentError("Slice outside parameter range."))
    key = (diagram_key(b), p)
    if b.slice.key != key
        b.slice.value = sample_diagram(b, p)
        b.slice.key = key
    end
    return b.slice.value
end

include("branches.jl")
include("critical.jl")
