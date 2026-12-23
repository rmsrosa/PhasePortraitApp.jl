export Linearization, linearization, equilibria!

"""Numerical linearization at a planar equilibrium. Jacobian entries are in row order."""
struct Linearization
    point::Point
    jacobian::NTuple{4,Float64}
    eigenvalues::NTuple{2,ComplexF64}
    kind::Symbol
end

# Compare centered differences at two scales, and check one-sided agreement
# so a corner such as abs(x) cannot masquerade as a flat derivative.
function partials(p, point, axis)
    x, y = point
    span = p.bounds[2axis] - p.bounds[2axis-1]
    scale = max(abs(point[axis]), min(span, 1.0))
    h = 1e-5 * scale
    f(t) = axis == 1 ? velocity(x+t, y, p.system) : velocity(x, y+t, p.system)
    a, b, c, d, e = f(-h), f(-h/2), f(0.), f(h/2), f(h)
    return ntuple(2) do i
        coarse = (e[i]-a[i])/(2h)
        fine = (d[i]-b[i])/h
        left, right = (c[i]-b[i])/(h/2), (d[i]-c[i])/(h/2)
        # For a smooth function, the jump in the two one-sided estimates
        # halves with h. A kink leaves a nonzero extrapolated jump.
        jump = 2*(right-left) - ((e[i]-c[i]) - (c[i]-a[i]))/h
        slope = (4fine-coarse)/3
        err = max(abs(fine-coarse), abs(jump), 32eps(Float64)*maximum(abs, (a[i],b[i],c[i],d[i],e[i]))/h)
        (slope, err)
    end
end

"""Classify local linear stability without making nonlinear center claims."""
function linearization(p, point)
    (a, ea), (c, ec) = partials(p, point, 1)
    (b, eb), (d, ed) = partials(p, point, 2)
    jac = (a,b,c,d)
    unknown = Linearization(point, jac, (complex(NaN,NaN), complex(NaN,NaN)), :inconclusive)
    scale = maximum(abs, jac)
    err = max(ea, eb, ec, ed)
    isfinite(scale) && isfinite(err) || return unknown
    if iszero(scale)
        return iszero(err) ? Linearization(point, jac, (0im,0im), :nonhyperbolic) : unknown
    end
    # Scale before forming the quadratic. Use the determinant to recover
    # the smaller real root without cancelling two nearly equal numbers.
    a, b, c, d = a/scale, b/scale, c/scale, d/scale
    tol = max(64eps(Float64), 8err/scale)
    tol < 1e-3 || return unknown
    tr = (a+d)/2
    det = a*d-b*c
    disc = ((a-d)/2)^2 + b*c
    if disc < 0
        re, im_part = tr*scale, sqrt(-disc)*scale
        values = (complex(re, im_part), complex(re, -im_part))
    else
        first = tr + copysign(sqrt(disc), tr)
        second = iszero(first) ? 0. : det/first
        values = (complex(first*scale), complex(second*scale))
    end
    all(isfinite, values) || return unknown
    kind = if abs(det) <= tol || (disc < 0 && abs(tr) <= tol)
        :nonhyperbolic
    elseif det < 0
        :saddle
    elseif disc < -tol
        tr < 0 ? :stable_focus : :unstable_focus
    elseif disc > tol || iszero(disc)
        tr < 0 ? :stable_node : :unstable_node
    else
        tr < 0 ? :sink : :source
    end
    return Linearization(point, jac, values, kind)
end

function equilibria!(cache, p)
    key = (modelkey(p), p.bounds)
    if cache.analysis.key != key
        cache.analysis.value = [linearization(p, q) for q in fixedpoints(p, cache)]
        cache.analysis.key = key
    end
    return cache.analysis.value
end
