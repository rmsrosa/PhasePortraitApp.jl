# Accept actual runtime strings from the browser via the Wasm module's memory.
reserve_input(n::Int32) = W.linear_mem_ensure!(n)

function input_string(offset, len)
    bytes = Vector{UInt8}(undef, len)
    for i in 1:len
        bytes[i] = W.linear_mem_load_u8(Int32(offset+i-1))
    end
    return String(bytes)
end

function equations(nx::Int32, ny::Int32, x::Float64, y::Float64)
    0 < nx <= 1024 && 0 < ny <= 1024 || return Int32(-1)
    try
        system = PlanarSystem((input_string(0, nx), input_string(nx, ny)))
        for i in eachindex(system.values)
            system.values[i] = Float64(i)
        end
        dx, dy = velocity(x, y, system)
        W.linear_mem_store_f64!(Int32(0), dx)
        W.linear_mem_store_f64!(Int32(8), dy)
        return Int32(length(system.names))
    catch err
        err isa ArgumentError || rethrow()
        return Int32(-1)
    end
end
