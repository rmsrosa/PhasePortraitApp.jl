import PhasePortraitApp as P
using OrdinaryDiffEqTsit5, StaticArrays

# Avoid splatting a runtime-length vector into a vararg constructor.
WasmTarget.@wasm_overlay function P.with_parameters(s::PlanarSystem, values::Vector{Float64})
    length(values) == length(s.names) || throw(ArgumentError("Wrong parameter count."))
    return PlanarSystem(s.rhs, s.terms, s.names, copy(values))
end

# The shared engine samples aligned grids. Specialize the contour vertex type.
WasmTarget.@wasm_overlay function P.Contour.contour(x, y, z::Matrix{Float64}, level::Float64)
    return @inline P.Contour.trace_contour(x, y, z, level, P.Contour.get_level_cells(z, level), Point)
end

# Replace the zero-valued trim patch only in this WASM build.
WasmTarget.@wasm_overlay function Base.time_ns()
    return UInt64(trunc(ccall((:now, "clock"), Float64, ()) * 1e6))
end

# The solver only mutates the counters. Share the read-only system for this
# solve, avoiding generic recursivecopy and its dynamic IdDict operations.
WasmTarget.@wasm_overlay function Base.deepcopy(b::P.SolveBudget)
    return P.SolveBudget(b.system, b.calls, b.start)
end

# Mirror the native sampling and solver settings, with
# explicit in-place dispatch and statically sized points at the output.
WasmTarget.@wasm_overlay function P.integrate(p, seed)
    budget = P.SolveBudget(p.system, 0, 0)
    problem = ODEProblem{true}(P.oscillator!, [seed[1], seed[2]], (0., p.final_time), budget)
    magnitude = maximum(abs, seed)
    atol = iszero(magnitude) ? 1e-9 : clamp(1e-9 * magnitude, floatmin(Float64), 1e-9)
    intervals = ceil(Int, clamp(p.final_time / 0.02, 1, 6000))
    times = range(0., p.final_time; length=intervals + 1)
    sol = try
        solve(problem, Tsit5(); alias=P.SciMLBase.ODEAliasSpecifier(alias_p=true),
              saveat=times, abstol=atol, reltol=1e-7, maxiters=30_000)
    catch err
        err isa Union{P.IntegrationFailure,DomainError,OverflowError,InexactError} || rethrow()
        return Path[]
    end
    P.SciMLBase.successful_retcode(sol) && all(u -> all(isfinite, u), sol.u) || return Path[]
    return Path[Point[(u[1],u[2]) for u in sol.u]]
end
