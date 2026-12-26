import PhasePortraitApp as P
using OrdinaryDiffEqTsit5, StaticArrays

# Avoid splatting a runtime-length vector into a vararg constructor.
WasmTarget.@wasm_overlay function P.with_parameters(s::PlanarSystem, values::Vector{Float64})
    length(values) == length(s.names) || throw(ArgumentError("Wrong parameter count."))
    return PlanarSystem(s.rhs, s.terms, s.names, copy(values), s.timed)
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
