export manifolds!

# Use the longer row of J - λI to avoid cancellation near a coordinate axis.
# Scale first so the row norm remains representable at large rates.
function eigendirection(eq, rate)
    a,b,c,d = eq.jacobian
    scale = max(abs(rate), abs(a), abs(b), abs(c), abs(d))
    u,v = a/scale-rate/scale, b/scale
    w,z = c/scale, d/scale-rate/scale
    if hypot(w,z) > hypot(u,v)
        u,v = w,z
    end
    norm = hypot(u,v)
    return (-v/norm, u/norm)
end

function in_view(point, bounds)
    a,b,c,d = bounds
    return a <= point[1] <= b && c <= point[2] <= d
end

# Each branch starts a small fraction of the viewport from the saddle.
# Trace outward in negative time on the stable eigenspace, positive on the
# unstable one. A rate-scaled horizon makes the geometry independent of a
# uniform change of time units. Stop at the first exit, before a runaway.
function trace_branch(p, origin, seed, rate)
    duration = 24 / rate
    isfinite(duration) && validseed(seed) && seed != origin || return Path(), false
    in_view(seed, p.bounds) || return Path(), true
    path = Point[origin, seed]
    try
        integrator = flow_integrator(p.system, seed, duration, 1200)
        while abs(integrator.t) < abs(duration)
            previous = integrator.t
            SciMLBase.step!(integrator)
            integrator.t != previous || return Path(), false
            in_view(integrator.u, p.bounds) || break
        end
        for u in integrator.sol.u
            point = (u[1],u[2])
            validseed(point) || return Path(), false
            point != last(path) && push!(path, point)
            in_view(point, p.bounds) || break
        end
        # The last accepted step can cross the boundary between save times.
        if in_view(last(path), p.bounds) && !in_view(integrator.u, p.bounds)
            point = (integrator.u[1], integrator.u[2])
            validseed(point) || return Path(), false
            push!(path, point)
        end
    catch err
        integration_error(err) || rethrow()
        return Path(), false
    end
    rate < 0 && reverse!(path)
    return path, true
end

function trace_manifolds(p, equilibria)
    stable, unstable = Path[], Path[]
    a,b,c,d = p.bounds
    incomplete = false
    attempts = 0
    start = time_ns()
    for eq in equilibria
        eq.kind == :saddle && in_view(eq.point, p.bounds) || continue
        x,y = eq.point
        for value in eq.eigenvalues
            rate = real(value)
            u,v = eigendirection(eq, rate)
            offset = 1e-5 / hypot(u/(b-a), v/(d-c))
            for sign in (-1,1)
                # Bound total work as well as individual solves in dense plots.
                if attempts >= 128 || (attempts > 0 && time_ns()-start > 2SOLVE_TIME_NS)
                    return Manifolds(stable, unstable, true)
                end
                seed = (x+sign*offset*u, y+sign*offset*v)
                path, ok = trace_branch(p, eq.point, seed, rate)
                attempts += 1
                incomplete |= !ok
                isempty(path) || push!(rate < 0 ? stable : unstable, path)
            end
        end
    end
    return Manifolds(stable, unstable, incomplete)
end

"""Cached visible stable and unstable saddle branches in increasing physical time."""
function manifolds!(cache, p)
    validbounds(p.bounds) || throw(ArgumentError(BOUNDS_MESSAGE))
    key = (modelkey(p), p.bounds)
    if cache.manifolds.key != key
        cache.manifolds.value = trace_manifolds(p, equilibria!(cache, p))
        cache.manifolds.key = key
    end
    return cache.manifolds.value
end
