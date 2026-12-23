export critical_points!, infinity_parameter

# Use the known compactification of the example only. With z = 1/x,
# the nonzero equilibria satisfy z² = λ. An exit from the viewport alone
# says nothing about a bifurcation at infinity.
infinity_parameter(b) = b.rhs == INFINITY_RHS ? 0.0 : nothing

# Local derivatives in units of the two stencil widths. Fourth-order first
# derivatives avoid shifting the critical parameter of a cubic pitchfork.
function critical_stencil(b, values, p, x, h, k)
    f(i,j) = scalar(b, values, p+i*h, x+j*k)
    z = f(0,0)
    l, r, u, v = f(-1,0), f(1,0), f(0,-1), f(0,1)
    ll, rr, uu, vv = f(-2,0), f(2,0), f(0,-2), f(0,2)
    fp = (8*(r-l) - (rr-ll))/12
    fx = (8*(v-u) - (vv-uu))/12
    pp = (l-z)+(r-z)
    xx = (16*((u-z)+(v-z)) - ((uu-z)+(vv-z)))/12
    px = (f(1,1)-f(1,-1)-f(-1,1)+f(-1,-1))/4
    xxx = (vv-uu)/2 - (v-u)
    return z, fp, fx, pp, px, xx, xxx
end

# Folds solve (f, f_x) = 0. At a crossing or pitchfork that system is
# singular, so find the stationary point of f and test its level separately.
function refine_critical(b, values, seed, h, k, stationary)
    p, x = seed
    for _ in 1:18
        z, fp, fx, pp, px, xx, xxx = critical_stencil(b, values, p, x, h, k)
        g, a, c = stationary ? (fp, pp, px) : (z, fp, fx)
        det = a*xx - c*px
        isfinite(det) && !iszero(det) || return nothing
        dp = (c*fx - xx*g)/det
        dx = (px*g - a*fx)/det
        p += dp*h
        x += dx*k
        abs(p-seed[1]) <= 100h && abs(x-seed[2]) <= 100k || return nothing
        max(abs(dp), abs(dx)) < 1e-6 || continue
        lo, hi, bottom, top = diagram_bounds(b)
        abs(p) < 1e-8h && (p = 0.0)
        abs(x) < 1e-8k && (x = 0.0)
        lo <= p <= hi && bottom <= x <= top || return nothing
        coarse = critical_stencil(b, values, p, x, h, k)
        fine = critical_stencil(b, values, p, x, h/2, k/2)
        z, fp, fx, pp, px, xx, xxx = fine
        scale = max(abs(fp), abs(px), abs(xx), abs(xxx), abs(pp))
        isfinite(scale) && scale > 0 || return nothing
        max(abs(z), abs(fx)) <= 1e-6*scale || return nothing
        # Refuse unresolved derivatives (including corners and flat roots).
        resolved(a, c) = abs(a) > max(1e-7*scale, 8abs(a-c))
        if !stationary
            resolved(fp, coarse[2]/2) && resolved(xx, coarse[6]/4) || return nothing
            return CriticalPoint((p,x), :fold)
        end
        abs(fp) <= 1e-6*scale && px^2 > pp*xx || return nothing
        discriminant = px^2-pp*xx
        reference = (coarse[5]^2-coarse[4]*coarse[6])/16
        discriminant > max(1e-10*scale^2, 8abs(discriminant-reference)) || return nothing
        if resolved(xx, coarse[6]/4)
            return CriticalPoint((p,x), :transcritical)
        end
        abs(xx) < 1e-6*scale && resolved(px, coarse[5]/4) &&
            resolved(xxx, coarse[7]/8) || return nothing
        return CriticalPoint((p,x), xxx < 0 ? :supercritical : :subcritical)
    end
    return nothing
end

function find_critical(b)
    d = diagram!(b)
    a, c, lo, hi = diagram_bounds(b)
    h, k = (c-a)*1e-4, (hi-lo)*1e-4
    events = CriticalPoint[]
    h > 0 && k > 0 || return events
    values = [s.value for s in b.settings]
    # Seed from nearby opposite stabilities, including crossings between
    # columns. Also try sampled tangencies. Bound work for degenerate curves.
    n = DIAGRAM_CELLS
    cell(p,x) = (round(Int,n*((p-a)/(c-a))), round(Int,n*((x-lo)/(hi-lo))))
    nearby = Set{Tuple{Int,Int}}()
    for pt in d.stable
        push!(nearby, cell(pt...))
    end
    attempts = 0
    for group in (d.unstable, d.inconclusive), seed in group
        if group === d.unstable
            i,j = cell(seed...)
            close = false
            for u in i-2:i+2, v in j-2:j+2
                if (u,v) in nearby
                    close = true
                    break
                end
            end
            close || continue
        end
        attempts += 1
        attempts > 256 && break
        for stationary in (true, false)
            event = refine_critical(b, values, seed, h, k, stationary)
            isnothing(event) && continue
            p,x = event.point
            duplicate = false
            for e in events
                if abs(p-e.point[1]) < 0.01h && abs(x-e.point[2]) < 0.01k
                    duplicate = true
                    break
                end
            end
            duplicate || push!(events, event)
            break
        end
    end
    return events
end

"""Numerical candidates for isolated scalar bifurcations in the visible window."""
critical_points!(b) = cached!(b.events, diagram_key(b), find_critical, b)
