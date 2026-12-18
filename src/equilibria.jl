# Refine cells that bracket both zero sets. Work in grid units so that
# tolerances and finite differences follow the scale of each axis.
function fixedpoints(p)
    p.system.rhs == DEFAULT_SYSTEM.rhs && return Point[(0., 0.)]
    a, b, c, d = p.bounds
    n = 32
    hx, hy = (b-a)/n, (d-c)/n
    f(u, v) = velocity(a + hx*u, c + hy*v, p.system)
    grid = [f(i, j) for i in 0:n, j in 0:n]
    roots = Point[]
    for i in 1:n, j in 1:n
        cell = (grid[i,j], grid[i+1,j], grid[i,j+1], grid[i+1,j+1])
        all(validseed, cell) || continue
        all(k -> minimum(t -> t[k], cell) <= 0 <= maximum(t -> t[k], cell), 1:2) || continue
        sx, sy = maximum(abs ∘ first, cell), maximum(abs ∘ last, cell)
        sx > 0 && sy > 0 || continue
        u, v = i-0.5, j-0.5
        h = 1e-5
        for _ in 1:15
            r, s = f(u, v) ./ (sx, sy)
            rx, sx1 = (f(u+h,v) .- f(u-h,v)) ./ (2h*sx, 2h*sy)
            ry, sy1 = (f(u,v+h) .- f(u,v-h)) ./ (2h*sx, 2h*sy)
            det = rx*sy1 - ry*sx1
            isfinite(det) && abs(det) > 1e-12 || break
            du, dv = (r*sy1-s*ry)/det, (s*rx-r*sx1)/det
            u -= du
            v -= dv
            i-2 <= u <= i+1 && j-2 <= v <= j+1 || break
            if max(abs(du), abs(dv), abs(r), abs(s)) < 1e-9
                -1e-8 <= u <= n+1e-8 && -1e-8 <= v <= n+1e-8 || break
                x, y = clamp(a+hx*u,a,b), clamp(c+hy*v,c,d)
                any(t -> abs(t[1]-x) <= hx*1e-6 && abs(t[2]-y) <= hy*1e-6, roots) ||
                    push!(roots, (x,y))
                break
            end
        end
    end
    return roots
end

fixedpoints(p, cache) = cached!(cache.roots, (modelkey(p), p.bounds), fixedpoints, p)
