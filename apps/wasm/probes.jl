# Compile one export at a time. One unsupported call must not hide other results.
using PhasePortraitApp, OrdinaryDiffEqTsit5, StaticArrays
import WasmTarget
const W = WasmTarget
import PhasePortraitApp as P

vdp(x, y, λ) = velocity(x, y, λ)[2]
power(x, y, λ) = x^λ
clock(x, y, λ) = Float64(time_ns())
# Negative controls for the old frontend. The shared parser has its own UTF-8 probe.
regex(x, y, λ) = Float64(occursin(r"[^a-z]", x > 0 ? "x" : "x+1"))
parser(x, y, λ) = Float64(Meta.parse(x > 0 ? "x" : "y") === :x)
function exceptions(x, y, λ)
    try
        x > 0 && throw(P.IntegrationFailure())
        return y
    catch e
        e isa P.IntegrationFailure || rethrow()
        return λ
    end
end
function dispatch(x, y, λ)
    fs = Any[sin, cos]
    return fs[x > 0 ? 1 : 2](y)::Float64
end
const TREE = PlanarSystem(("x", "y+a*x^2"))
tree(x, y, λ) = P.evaluate(TREE.terms[2], x, y, [λ])
field(x, y, λ) = P.arrows(Portrait(; λ))[1][2][1]
function curves(x, y, λ)
    dx, dy = P.zerosets(Portrait(; λ))
    return Float64(length(dx) + length(dy))
end
roots(x, y, λ) = Float64(length(fixedpoints(Portrait(; λ))))
const SADDLE = PlanarSystem(("x", "-y"))
newton(x, y, λ) = Float64(length(fixedpoints(Portrait(system=SADDLE))))
function slot(x, y, λ)
    cache = Cache()
    p = Portrait(; λ)
    points = fixedpoints(p, cache)
    reused = points === fixedpoints(p, cache)
    invalidated = points !== fixedpoints(Portrait(λ=λ+1), cache)
    return Float64(reused && invalidated)
end
function caching(x, y, λ)
    cache = Cache()
    p = Portrait(; λ, trajectory=false, nullclines=false)
    first = layers!(cache, p)
    return Float64(first.field === layers!(cache, p).field)
end
function original(x, y, λ)
    paths = P.integrate(Portrait(; λ), (x,y))
    return last(only(paths))[1]
end
rhs(u, λ, t) = SVector(velocity(u[1], u[2], λ))
function adaptive(x, y, λ)
    problem = ODEProblem{false}(rhs, SVector(x,y), (0.,24.), λ)
    sol = solve(problem, Tsit5(); reltol=1e-7, abstol=1e-9, saveat=0.02, maxiters=30_000)
    return sol.u[end][1]
end

# Run with a separate Julia process so the baseline has no custom overlays.
adapted = "--adapted" in ARGS
adapted && include("adapters.jl")
const OUT = joinpath(@__DIR__, "probes")
mkpath(OUT)
for f in (vdp, power, clock, exceptions, dispatch, regex, parser, tree, field, curves,
          roots, newton, slot, caching, adaptive, original)
    name = string(nameof(f))
    isempty(ARGS) || name in ARGS || continue
    adapted && (name *= "_adapted")
    path = joinpath(OUT, name)
    rm(path * ".wasm"; force=true)
    rm(path * ".log"; force=true)
    # Use a separate, native evaluation of the identical entry point.
    open(path * ".txt", "w") do io
        for args in ((2.,0.,1.), (1.5,-0.25,0.5), (-1.,0.25,0.))
            println(io, f(args...))
        end
    end
    println("Compiling ", name)
    flush(stdout)
    try
        elapsed = @elapsed bytes = W.compile(W.Entry(f, (Float64, Float64, Float64); name);
                                            config=W.Config(ir_cache=true, host_modules=["clock"]))
        write(path * ".wasm", bytes)
        println(name, " ", length(bytes), " bytes in ", elapsed, " s")
    catch err
        err isa InterruptException && rethrow()
        message = sprint(showerror, err)
        write(path * ".log", message)
        println(name, " failed: ", first(message, 200))
    end
    flush(stdout)
end
