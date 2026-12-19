# Return the indices of forward steps to mark. Measure spacing relative to
# the visible bounds and avoid piling arrowheads up on repeated revolutions.
function arrow_indices(path, bounds)
    a, b, c, d = bounds
    separation(p, q) = ((p[1]-q[1])/(b-a))^2 + ((p[2]-q[2])/(d-c))^2
    selected = Int[]
    isempty(path) && return selected
    # Greedily mark the sample farthest from the start and existing heads.
    # Keep only forward segments with a visible tip and a usable direction.
    gaps = zeros(length(path))
    for i in 2:length(path)
        x, y = path[i]
        a <= x <= b && c <= y <= d || continue
        path[i] == path[i-1] && continue
        gaps[i] = separation(path[i], first(path))
    end
    for n in 1:6
        gap, i = findmax(gaps)
        gap >= (n == 1 ? 0.04 : 0.14)^2 || break
        push!(selected, i)
        for j in eachindex(gaps)
            gaps[j] = min(gaps[j], separation(path[i], path[j]))
        end
    end
    return selected
end

# Use the selection index even when a preceding solve failed.
function visible_orbits(cache, seeds, palette)
    return ((path, palette[mod1(i, length(palette))])
            for (i, seed) in enumerate(seeds) for path in cache.solutions[seed])
end

function diagram_series(orbits, palette)
    return ((o.path, palette[mod1(i, length(palette))])
            for (i, o) in enumerate(orbits) if length(o.path) > 1)
end
