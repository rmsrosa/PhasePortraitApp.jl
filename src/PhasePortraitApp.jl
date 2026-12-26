module PhasePortraitApp

using OrdinaryDiffEqTsit5: ODEProblem, Tsit5, SciMLBase
import Contour

export DIRECTIONS, Portrait, Cache, layers!, velocity, Point, Path
export fixedpoints, parse_limits, DENSITIES
export validbounds, validseed, parsebounds, parse_final_time, trajectory_failed

const DIRECTIONS = (:forward, :backward, :both)
const DENSITIES = 5:41
const Point = NTuple{2,Float64}
const Path = Vector{Point}
const Bounds = NTuple{4,Float64}

include("systems.jl")

Base.@kwdef struct Portrait
    λ::Float64 = 1.0
    system::PlanarSystem = with_parameters(DEFAULT_SYSTEM, (λ,))
    bounds::Bounds = (-3., 3., -4., 4.)
    final_time::Float64 = 24.0
    direction::Symbol = :forward
    seed::Point = (2., 0.)
    trajectory::Bool = true
    density::Int = 19
    field::Bool = true
    nullclines::Bool = true
    equal::Bool = true
end

const BOUNDS_MESSAGE = "Use finite, increasing limits with finite spans."
const TIME_MESSAGE = "Final time must be finite and positive."
const SEED_MESSAGE = "Choose a finite initial point."
const SOLVE_MESSAGE = "Trajectory unavailable for at least one starting point. Try changing parameters or final time."

function valid_limits(lo, hi)
    lo isa Real && hi isa Real || return false
    return isfinite(lo) && isfinite(hi) && 0 < Float64(hi) - Float64(lo) < Inf
end

function parse_limits(lower, upper)
    lo, hi = tryparse(Float64, lower), tryparse(Float64, upper)
    (isnothing(lo) || isnothing(hi)) && return nothing
    return valid_limits(lo, hi) ? (lo, hi) : nothing
end

function validbounds(bounds)
    length(bounds) == 4 || return false
    a, b, c, d = bounds
    return valid_limits(a, b) && valid_limits(c, d)
end

validseed(seed) = length(seed) == 2 && all(x -> x isa Real && isfinite(Float64(x)), seed)

"""Parse a complete axis edit. A missing result leaves the previous view in use."""
function parsebounds(fields)
    length(fields) == 4 || return nothing
    x = parse_limits(fields[1], fields[2])
    y = parse_limits(fields[3], fields[4])
    (isnothing(x) || isnothing(y)) && return nothing
    return (x..., y...)
end

valid_final_time(t) = t isa Real && isfinite(t) && t > 0

function parse_final_time(text)
    t = tryparse(Float64, text)
    return valid_final_time(t) ? t : nothing
end

function velocity(x, y, λ)
    # Avoid 0 * Inf in the harmonic case and along the horizontal axis.
    return (y, iszero(λ) || iszero(y) ? -x : λ * (1 - x^2) * y - x)
end

struct IntegrationFailure <: Exception end

const SOLVE_TIME_NS = 150_000_000
const CHECK_INTERVAL = 128

# Check elapsed time inside the RHS so rejected steps also consume the budget.
mutable struct SolveBudget
    system::Union{Float64,PlanarSystem}
    calls::Int
    start::UInt64
end

function oscillator!(du, u, budget, t)
    budget.calls += 1
    # Start timing after solver initialization and first-use compilation.
    if budget.calls == CHECK_INTERVAL
        budget.start = time_ns()
    elseif budget.calls % CHECK_INTERVAL == 0
        time_ns() - budget.start > SOLVE_TIME_NS && throw(IntegrationFailure())
    end
    du[1], du[2] = velocity(u[1], u[2], budget.system)
    all(isfinite, du) || throw(IntegrationFailure())
    return nothing
end

include("equilibria.jl")
include("stability.jl")

# Construct a concrete two-component problem for both native and WASM builds.
function flow_integrator(system, seed, duration, intervals)
    budget = SolveBudget(system, 0, 0)
    problem = ODEProblem{true}(oscillator!, [seed[1], seed[2]], (0., duration), budget)
    magnitude = maximum(abs, seed)
    atol = iszero(magnitude) ? 1e-9 : clamp(1e-9 * magnitude, floatmin(Float64), 1e-9)
    times = range(0., duration; length=intervals + 1)
    return SciMLBase.init(problem, Tsit5(); alias=SciMLBase.ODEAliasSpecifier(alias_p=true),
                          saveat=times, abstol=atol, reltol=1e-7, maxiters=30_000)
end

integration_error(err) = err isa Union{IntegrationFailure,DomainError,OverflowError,InexactError}

function integrate(p, seed, backward, truncated)
    duration = backward ? -p.final_time : p.final_time
    intervals = ceil(Int, clamp(p.final_time / 0.02, 1, 6000))
    # Near a finite-time escape the solver can stop before even the first
    # save time. Keep accepted steps as a fallback, never rejected stages.
    accepted = Point[seed]
    path = try
        integrator = flow_integrator(p.system, seed, duration, intervals)
        while abs(integrator.t) < abs(duration)
            previous = integrator.t
            SciMLBase.step!(integrator)
            integrator.t == previous && break
            point = (integrator.u[1], integrator.u[2])
            validseed(point) || break
            length(accepted) < 6001 && push!(accepted, point)
        end
        sol = integrator.sol
        if integrator.t == duration && all(u -> all(isfinite, u), sol.u)
            Point[(u[1],u[2]) for u in sol.u]
        elseif length(accepted) > 1 &&
               sol.retcode in (SciMLBase.ReturnCode.Unstable, SciMLBase.ReturnCode.DtLessThanMin)
            push!(truncated, seed)
            accepted
        else
            return Path[]
        end
    catch err
        integration_error(err) || rethrow()
        return Path[]
    end
    # Render every segment in increasing physical time, including its arrows.
    backward && reverse!(path)
    return Path[path]
end

# A successful two-sided orbit contributes one path per direction. A failed
# half never discards the successful half or changes the other seeds' colors.
trajectory_failed(p, layers, count=1) =
    p.trajectory && length(layers.orbit) < count * (p.direction == :both ? 2 : 1)

function arrows(p)
    a, b, c, d = p.bounds
    n = p.density + 1
    h = min(b-a, d-c) / (3n)
    paths = Path[]
    for x in range(a,b; length=n+1)[2:end-1], y in range(c,d; length=n+1)[2:end-1]
        u, v = velocity(x, y, p.system)
        speed = hypot(u, v)
        isfinite(speed) && speed > 0 || continue
        dx, dy = h * (u / speed), h * (v / speed)
        tip = (x+dx, y+dy)
        push!(paths, [(x-dx,y-dy), tip, (x+0.4dx-0.36dy,y+0.4dy+0.36dx),
                      tip, (x+0.4dx+0.36dy,y+0.4dy-0.36dx)])
    end
    return paths
end

function zerosets(p)
    a, b, c, d = p.bounds
    xs, ys = range(a,b; length=202), range(c,d; length=202)
    grid = [p.system.timed ? time_levels(p.system, x, y) : velocity(x,y,p.system)
            for x in xs, y in ys]
    return ntuple(2) do i
        values = getindex.(grid, i)
        p.system.timed && return time_contours(p.system,xs,ys,values,i)
        scale = maximum(abs, values)
        # Keep Contour's interpolation products representable across scales.
        isfinite(scale) && scale > 0 || return Path[]
        values ./= scale
        level = Contour.contour(xs, ys, values, 0.)
        Path[collect(zip(Contour.coordinates(line)...)) for line in Contour.lines(level)]
    end
end

# One entry per layer, bounded even during long slider drags.
mutable struct Slot{K,V}
    key::Union{Nothing,K}
    value::V
end

const ModelKey = Tuple{NTuple{2,String},Vector{Float64},Bool}
modelkey(p) = (p.system.rhs, copy(p.system.values), p.system.timed)

struct Manifolds
    stable::Vector{Path}
    unstable::Vector{Path}
    incomplete::Bool
end

struct Cache
    orbit::Slot{Tuple{ModelKey,Float64,Path,Symbol},Vector{Path}}
    solutions::Dict{Point,Vector{Path}}
    truncated::Set{Point}
    field::Slot{Tuple{ModelKey,Bounds,Int},Vector{Path}}
    curves::Slot{Tuple{ModelKey,Bounds},NTuple{2,Vector{Path}}}
    roots::Slot{Tuple{ModelKey,Bounds},Path}
    analysis::Slot{Tuple{ModelKey,Bounds},Vector{Linearization}}
    manifolds::Slot{Tuple{ModelKey,Bounds},Manifolds}
    Cache() = new(Slot{Tuple{ModelKey,Float64,Path,Symbol},Vector{Path}}(nothing, Path[]),
                  Dict{Point,Vector{Path}}(), Set{Point}(),
                  Slot{Tuple{ModelKey,Bounds,Int},Vector{Path}}(nothing, Path[]),
                  Slot{Tuple{ModelKey,Bounds},NTuple{2,Vector{Path}}}(nothing, (Path[],Path[])),
                  Slot{Tuple{ModelKey,Bounds},Path}(nothing, Point[]),
                  Slot{Tuple{ModelKey,Bounds},Vector{Linearization}}(nothing, Linearization[]),
                  Slot{Tuple{ModelKey,Bounds},Manifolds}(nothing, Manifolds(Path[],Path[],false)))
end

function cached!(slot, key, compute, p)
    if key != slot.key
        slot.value = compute(p)
        slot.key = key
    end
    return slot.value
end

include("bifurcation.jl")
include("manifolds.jl")
include("scalar.jl")

# Retain only the active initial points. Adding a point only solves the new orbit.
function orbits!(cache, p, seeds)
    slot = cache.orbit
    old = slot.key
    if isnothing(old) || old[1] != modelkey(p) || old[2] != p.final_time || old[4] != p.direction
        empty!(cache.solutions)
        empty!(cache.truncated)
    elseif old[3] == seeds
        return slot.value
    else
        active = Set(seeds)
        filter!(seed -> seed in active, cache.truncated)
        filter!(pair -> first(pair) in active, cache.solutions)
    end
    paths = Path[]
    for seed in seeds
        solution = get!(cache.solutions, seed) do
            parts = Path[]
            p.direction != :forward && append!(parts, integrate(p, seed, true, cache.truncated))
            p.direction != :backward && append!(parts, integrate(p, seed, false, cache.truncated))
            parts
        end
        append!(paths, solution)
    end
    slot.key = (modelkey(p), p.final_time, copy(seeds), p.direction)
    slot.value = paths
    return paths
end

"""Return read-only paths in data coordinates. Use one cache per viewer."""
function layers!(cache, p, seeds::Path=Point[p.seed])
    validbounds(p.bounds) || throw(ArgumentError(BOUNDS_MESSAGE))
    p.direction in DIRECTIONS || throw(ArgumentError("Invalid integration direction"))
    valid_final_time(p.final_time) || throw(ArgumentError(TIME_MESSAGE))
    p.density in DENSITIES || throw(ArgumentError("Invalid grid density"))
    validseed(p.seed) && all(validseed, seeds) || throw(ArgumentError(SEED_MESSAGE))
    all(isfinite, p.system.values) || throw(ArgumentError("Parameter must be finite"))
    key = (modelkey(p), p.bounds)
    field = p.field ? cached!(cache.field, (key..., p.density), arrows, p) : Path[]
    dx, dy = p.nullclines ? cached!(cache.curves, key, zerosets, p) : (Path[],Path[])
    orbit = p.trajectory ? orbits!(cache, p, seeds) : Path[]
    return (; field, dx, dy, orbit)
end

end
