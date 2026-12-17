module PhasePortraitApp

using OrdinaryDiffEqTsit5: ODEProblem, Tsit5, solve, SciMLBase
import Contour

export Portrait, Cache, layers!, velocity, Point, Path

const Point = NTuple{2,Float64}
const Path = Vector{Point}
const Bounds = NTuple{4,Float64}

Base.@kwdef struct Portrait
    λ::Float64 = 1.0
    bounds::Bounds = (-3., 3., -4., 4.)
    seed::Point = (2., 0.)
    trajectory::Bool = true
    field::Bool = true
    nullclines::Bool = true
    equal::Bool = true
end

velocity(x, y, λ) = (y, λ * (1 - x^2) * y - x)

function oscillator!(du, u, λ, t)
    du[1], du[2] = velocity(u[1], u[2], λ)
    return nothing
end

function integrate(p)
    problem = ODEProblem(oscillator!, collect(p.seed), (0., 24.), p.λ)
    sol = solve(problem, Tsit5(); saveat=0.02, abstol=1e-9, reltol=1e-7)
    SciMLBase.successful_retcode(sol) || error("Integration failed: $(sol.retcode)")
    return Path[Point[Tuple(u) for u in sol.u]]
end

function arrows(p)
    a, b, c, d = p.bounds
    h = min(b-a, d-c) / 60
    paths = Path[]
    for x in range(a,b; length=21)[2:end-1], y in range(c,d; length=21)[2:end-1]
        u, v = velocity(x, y, p.λ)
        speed = hypot(u, v)
        iszero(speed) && continue
        dx, dy = h*u/speed, h*v/speed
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
        level = Contour.contour(xs, ys, getindex.(grid, i), 0.)
        Path[collect(zip(Contour.coordinates(line)...)) for line in Contour.lines(level)]
    end
end

# One entry per layer, bounded even during long slider drags.
mutable struct Slot{K,V}
    key::Union{Nothing,K}
    value::V
end

struct Cache
    orbit::Slot{Tuple{Float64,Point},Vector{Path}}
    field::Slot{Tuple{Float64,Bounds},Vector{Path}}
    curves::Slot{Tuple{Float64,Bounds},NTuple{2,Vector{Path}}}
    Cache() = new(Slot{Tuple{Float64,Point},Vector{Path}}(nothing, Path[]),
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
    a, b, c, d = p.bounds
    all(isfinite, p.bounds) && a < b && c < d || throw(ArgumentError("Invalid bounds"))
    isfinite(p.λ) && all(isfinite,p.seed) || throw(ArgumentError("Invalid parameters"))
    key = (p.λ, p.bounds)
    field = p.field ? cached!(cache.field, key, arrows, p) : Path[]
    dx, dy = p.nullclines ? cached!(cache.curves, key, zerosets, p) : (Path[],Path[])
    orbit = p.trajectory ? cached!(cache.orbit, (p.λ,p.seed), integrate, p) : Path[]
    return (; field, dx, dy, orbit)
end

end
