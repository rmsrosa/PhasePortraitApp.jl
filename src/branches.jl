# Link the refined roots on the edges of each sampling cell. Sorting by
# parameter alone would join separate roots at the same parameter and miss
# vertical branches. A vertex on a grid line belongs to both adjacent cells.
function branch_neighbors(model, points, styles)
    a, b, c, d = diagram_bounds(model)
    params = [p.value for p in model.settings]
    n = DIAGRAM_CELLS
    cells = Dict{Int,Vector{Int}}()
    corners = Set{Int}()
    neighbors = [Int[] for _ in points]
    for (i, (p, x)) in enumerate(points)
        u, v = n*((p-a)/(b-a)), n*((x-c)/(d-c))
        # Opposite scan directions may resolve the same grid corner twice.
        if abs(u-round(u)) < 1e-8 && abs(v-round(v)) < 1e-8
            corner = round(Int,u)*(n+1)+round(Int,v)
            corner in corners && continue
            push!(corners, corner)
            points[i] = (a+(b-a)*(round(u)/n), c+(d-c)*(round(v)/n))
        end
        for k in max(1,ceil(Int,u-1e-8)):min(n,floor(Int,u+1e-8)+1),
            j in max(1,ceil(Int,v-1e-8)):min(n,floor(Int,v+1e-8)+1)
            key = (k-1)*n + j
            push!(get!(cells, key, Int[]), i)
        end
    end
    for nodes in values(cells)
        for k in eachindex(nodes), j in 1:k-1
            u, v = nodes[k], nodes[j]
            p, x = points[u]
            q, y = points[v]
            # Preserve exact grid-aligned branches, but never shortcut across
            # a cell with several possible pairings.
            if p == q || x == y
                # Two distinct roots on one edge need not form a branch.
                mid = scalar(model, params, p+(q-p)/2, x+(y-x)/2)
                residual = max(abs(scalar(model, params, p, x)), abs(scalar(model, params, q, y)))
                isfinite(mid) && abs(mid) <= residual || continue
            elseif length(nodes) > 2 && styles[u] != 0 && styles[v] != 0
                continue
            end
            v in neighbors[u] && continue
            push!(neighbors[u], v)
            push!(neighbors[v], u)
        end
    end
    return neighbors
end

# Walk each edge once. Start at ends and junctions, then visit closed loops.
# A change in stability shares a vertex, keeping the two strokes contiguous.
function connect_branches(b)
    d = diagram!(b)
    points = [d.stable; d.unstable; d.inconclusive]
    styles = [fill(1,length(d.stable)); fill(2,length(d.unstable)); fill(0,length(d.inconclusive))]
    neighbors = branch_neighbors(b, points, styles)
    paths = (Path[], Path[])
    for loops in (false,true), i in eachindex(points)
        !loops && length(neighbors[i]) == 2 && continue
        while !isempty(neighbors[i])
            u = i
            style = styles[u]
            path = Point[points[u]]
            while !isempty(neighbors[u])
                v = pop!(neighbors[u])
                deleteat!(neighbors[v], something(findfirst(==(u), neighbors[v])))
                next = styles[v]
                if style != 0 && next != 0 && style != next
                    p, x = points[u]
                    q, y = points[v]
                    mid = (p+(q-p)/2, x+(y-x)/2)
                    push!(path, mid)
                    push!(paths[style], path)
                    path = Point[mid]
                end
                push!(path, points[v])
                style = next == 0 ? style : next
                u = v
                (length(neighbors[u]) != 1 || next == 0) && break
            end
            style == 0 || push!(paths[style], path)
        end
    end
    return Branches(paths...)
end

"""Connected stable and unstable paths in (parameter, state) coordinates."""
branches!(b) = cached!(b.branches, diagram_key(b), connect_branches, b)
