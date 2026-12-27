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

const SPREAD_ARROWS, ARC_ARROWS, END_ARROW = 1, 2, 3
const ARROW_PLACEMENTS = ["Spread", "Arc length", "End only"]

# Use the original style defaults until the user chooses a placement.
arrow_placement(style, choice) = choice == 0 ? (style == 1 ? SPREAD_ARROWS : ARC_ARROWS) : choice

# The two planar solves meet at the seed, in increasing time order. Treat
# them as a single trajectory for End only, without mutating cached paths.
function orbit_parts(parts, placement)
    placement == END_ARROW && length(parts) == 2 || return parts
    joined = copy(parts[1])
    pop!(joined)  # The second part already includes the seed.
    return [append!(joined, parts[2])]
end

# A solve can contribute zero, one or two paths. Carry its original index
# through rendering and hit testing, independent of palette and direction.
function indexed_orbits(cache, seeds, placement=SPREAD_ARROWS)
    return ((path, i) for (i, seed) in enumerate(seeds)
            for path in orbit_parts(cache.solutions[seed], placement))
end

indexed_diagram_orbits(orbits) = ((o.path, i) for (i, o) in enumerate(orbits) if length(o.path) > 1)

function visible_orbits(cache, seeds, palette, placement=SPREAD_ARROWS)
    return ((path, palette[mod1(i, length(palette))])
            for (path, i) in indexed_orbits(cache, seeds, placement))
end

function diagram_series(orbits, palette)
    return ((path, palette[mod1(i, length(palette))]) for (path, i) in indexed_diagram_orbits(orbits))
end

# Clip in data space before converting to Float32 screen coordinates.
function clip_segment(x, y, u, w, bounds)
    a, b, c, d = bounds
    for (lo, hi) in ((a,b), (c,d))
        min(x,u) > hi && return nothing
        max(x,u) < lo && return nothing
        if !(lo <= x <= hi)
            edge = clamp(x, lo, hi)
            y += (edge - x) / (u - x) * (w - y)
            x = edge
        end
        if !(lo <= u <= hi)
            edge = clamp(u, lo, hi)
            w += (edge - u) / (x - u) * (y - w)
            u = edge
        end
        x, y, u, w = y, x, w, u
    end
    return (x, y, u, w)
end

# A tip can be a rounding error past a vertex. Using that vertex as the
# tail collapses the tangent in Float32 screen coordinates. Translate the
# full segment to the tip and extend very short tangents for the renderer.
function tangent_step(tip, dx, dy, arc)
    scale = max(1., 0.01/arc)
    return ((tip[1]-scale*dx, tip[2]-scale*dy), tip)
end

# Place tips on the visible arc in normalized plot coordinates.
# Each pair is an independent tangent, so clipping never bridges a gap.
function arrow_steps(path, bounds, count, placement=count == 0 ? SPREAD_ARROWS : ARC_ARROWS)
    steps = Tuple{Point,Point}[]
    if placement == SPREAD_ARROWS
        for i in arrow_indices(path, bounds)
            push!(steps, (path[i-1],path[i]))
        end
        return steps
    end
    a,b,c,d = bounds
    width, height = b-a, d-c
    if placement == END_ARROW
        for i in length(path):-1:2
            segment = clip_segment(path[i-1]..., path[i]..., bounds)
            isnothing(segment) && continue
            x,y,u,v = segment
            arc = hypot((u-x)/width, (v-y)/height)
            isfinite(arc) && arc > 0 || continue
            push!(steps, tangent_step((u,v), u-x, v-y, arc))
            break
        end
        return steps
    end
    segments = NTuple{5,Float64}[]
    total = 0.
    for i in 2:length(path)
        segment = clip_segment(path[i-1]..., path[i]..., bounds)
        isnothing(segment) && continue
        x,y,u,v = segment
        arc = hypot((u-x)/width, (v-y)/height)
        isfinite(arc) && arc > 0 || continue
        push!(segments, (x,y,u-x,v-y,arc))
        total += arc
    end
    total < 0.04 && return steps
    n = min(count, max(1, floor(Int,total/0.09)))
    j, previous = 1, 0.
    for (x,y,dx,dy,arc) in segments
        while j <= n && j*total/(n+1) <= previous + arc
            t = (j*total/(n+1) - previous)/arc
            tip = (x+t*dx,y+t*dy)
            # Repeated revolutions can land on the same visible point.
            if !any(s -> hypot((tip[1]-s[2][1])/width, (tip[2]-s[2][2])/height) < 0.035, steps)
                push!(steps, tangent_step(tip, dx, dy, arc))
            end
            j += 1
        end
        previous += arc
    end
    return steps
end

# Hit-test rendered line segments, including long steps with no nearby sample.
# Work in pixels so anisotropic axes and zoom do not change the grab radius.
function nearest_orbit(series, seeds, show_starts, bounds, width, height, point, radius=7.)
    a,b,c,d = bounds
    x,y = point
    dx(u) = (u-x)/(b-a)*width
    dy(v) = (v-y)/(d-c)*height
    best = radius^2
    index = 0
    # Give an explicit start marker priority, even on overlapping trajectories.
    if show_starts
        for (i, (u,v)) in enumerate(seeds)
            a <= u <= b && c <= v <= d || continue
            distance = dx(u)^2 + dy(v)^2
            if distance <= best
                best, index = distance, i
            end
        end
        index != 0 && best <= 7.0^2 && return index
    end
    for (path, i) in series
        for j in 2:length(path)
            segment = clip_segment(path[j-1]..., path[j]..., bounds)
            isnothing(segment) && continue
            u,v,r,s = segment
            p,q = dx(u),dy(v)
            h,k = dx(r)-p,dy(s)-q
            norm2 = h*h + k*k
            norm2 > 0 || continue
            t = clamp(-(p*h + q*k)/norm2, 0., 1.)
            distance = (p+t*h)^2 + (q+t*k)^2
            if distance <= best
                best, index = distance, i
            end
        end
    end
    return index
end
