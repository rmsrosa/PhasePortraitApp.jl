module PhasePortraitApp

using OrdinaryDiffEqTsit5: ODEProblem, Tsit5, solve, SciMLBase
import Contour

export Portrait, Cache, layers!, velocity, Point, Path
export validbounds, validseed, parsebounds, parse_final_time, trajectory_failed

const Point = NTuple{2,Float64}
const Path = Vector{Point}
const Bounds = NTuple{4,Float64}

Base.@kwdef struct Portrait
    λ::Float64 = 1.0
    bounds::Bounds = (-3., 3., -4., 4.)
    final_time::Float64 = 24.0
    seed::Point = (2., 0.)
    trajectory::Bool = true
    field::Bool = true
    nullclines::Bool = true
    equal::Bool = true
end

const BOUNDS_MESSAGE = "Use finite, increasing limits with finite spans."
const TIME_MESSAGE = "Final time must be finite and positive."
const SEED_MESSAGE = "Choose a finite initial point."
const SOLVE_MESSAGE = "Trajectory unavailable. Try another initial point or λ."

function validbounds(bounds)
    length(bounds) == 4 && all(x -> x isa Real && isfinite(x), bounds) || return false
    a, b, c, d = Float64.(bounds)
    return 0 < b - a < Inf && 0 < d - c < Inf
end

validseed(seed) = length(seed) == 2 && all(x -> x isa Real && isfinite(Float64(x)), seed)

"""Parse a complete axis edit. A missing result leaves the previous view in use."""
function parsebounds(fields)
    limits = map(x -> tryparse(Float64, x), fields)
    return validbounds(limits) ? Tuple(limits) : nothing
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
    λ::Float64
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
    du[1], du[2] = velocity(u[1], u[2], budget.λ)
    all(isfinite, du) || throw(IntegrationFailure())
    return nothing
end

function integrate(p)
    budget = SolveBudget(p.λ, 0, 0)
    problem = ODEProblem(oscillator!, collect(p.seed), (0., p.final_time), budget)
    # Scale absolute tolerance down for very small orbits.
    magnitude = maximum(abs, p.seed)
    atol = iszero(magnitude) ? 1e-9 : clamp(1e-9 * magnitude, floatmin(Float64), 1e-9)
    # Bound plot memory independently of the requested integration duration.
    intervals = ceil(Int, clamp(p.final_time / 0.02, 1, 6000))
    times = range(0., p.final_time; length=intervals + 1)
    sol = try
        solve(problem, Tsit5(); saveat=times, abstol=atol, reltol=1e-7,
              maxiters=30_000)
    catch err
        err isa Union{IntegrationFailure,DomainError,OverflowError,InexactError} || rethrow()
        err isa IntegrationFailure || @warn "Trajectory integration failed" exception=err
        return Path[]
    end
    SciMLBase.successful_retcode(sol) && all(u -> all(isfinite, u), sol.u) || return Path[]
    return Path[Point[Tuple(u) for u in sol.u]]
end

# A failed solve is cached like any other result until the seed, λ or final time changes.
trajectory_failed(p, layers) = p.trajectory && isempty(layers.orbit)

function arrows(p)
    a, b, c, d = p.bounds
    h = min(b-a, d-c) / 60
    paths = Path[]
    for x in range(a,b; length=21)[2:end-1], y in range(c,d; length=21)[2:end-1]
        u, v = velocity(x, y, p.λ)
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
    grid = [velocity(x,y,p.λ) for x in xs, y in ys]
    return ntuple(2) do i
        values = getindex.(grid, i)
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

struct Cache
    orbit::Slot{Tuple{Float64,Point,Float64},Vector{Path}}
    field::Slot{Tuple{Float64,Bounds},Vector{Path}}
    curves::Slot{Tuple{Float64,Bounds},NTuple{2,Vector{Path}}}
    Cache() = new(Slot{Tuple{Float64,Point,Float64},Vector{Path}}(nothing, Path[]),
                  Slot{Tuple{Float64,Bounds},Vector{Path}}(nothing, Path[]),
                  Slot{Tuple{Float64,Bounds},NTuple{2,Vector{Path}}}(nothing, (Path[],Path[])))
end

function cached!(slot, key, compute, p)
    if key != slot.key
        slot.value = compute(p)
        slot.key = key
    end
    return slot.value
end

"""Return read-only paths in data coordinates. Use one cache per viewer."""
function layers!(cache, p)
    validbounds(p.bounds) || throw(ArgumentError(BOUNDS_MESSAGE))
    valid_final_time(p.final_time) || throw(ArgumentError(TIME_MESSAGE))
    validseed(p.seed) || throw(ArgumentError(SEED_MESSAGE))
    isfinite(p.λ) || throw(ArgumentError("Parameter must be finite"))
    key = (p.λ, p.bounds)
    field = p.field ? cached!(cache.field, key, arrows, p) : Path[]
    dx, dy = p.nullclines ? cached!(cache.curves, key, zerosets, p) : (Path[],Path[])
    orbit = p.trajectory ? cached!(cache.orbit, (p.λ, p.seed, p.final_time), integrate, p) : Path[]
    return (; field, dx, dy, orbit)
end

end
