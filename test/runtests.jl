using Test, PhasePortraitApp

@testset "Van der Pol" begin
    @test velocity(2, 1, 2) == (1,-8)
    cache = Cache()
    p = Portrait(λ=0., seed=(1.,0.))
    s = layers!(cache, p)
    @test length(only(s.orbit)) == 1201
    @test all(hypot(x-cos(t), y+sin(t)) < 1e-5
              for ((x,y),t) in zip(only(s.orbit), 0:0.02:24))
    @test length(s.field) == 360
    @test all(hypot((line[2] .- line[1])...) ≈ 0.2 for line in s.field)
    @test all(abs(y)<1e-12 for (x,y) in only(s.dx))
    @test all(abs(x)<1e-12 for (x,y) in only(s.dy))
    q = layers!(cache, Portrait())
    @test q.field !== s.field && q.orbit !== s.orbit
    @test length(q.dy) == 3
    @test all(abs(velocity(x,y,1)[2]) < 0.002 for line in q.dy for (x,y) in line)
    r = layers!(cache, Portrait(seed=(0.,0.)))
    @test r.field === q.field && r.dy === q.dy
    @test all(==((0.,0.)), only(r.orbit))
    z = layers!(cache, Portrait(seed=(0.,0.), bounds=(-1.,1.,-3.,2.)))
    @test z.orbit === r.orbit && z.field !== r.field
    @test all(isempty, layers!(cache, Portrait(field=false, trajectory=false, nullclines=false)))
    @test_throws ArgumentError layers!(cache, Portrait(bounds=(1.,0.,1.,2.)))
end

@testset "Layer dependencies" begin
    cache = Cache()
    @test isempty(layers!(cache, Portrait(trajectory=false)).orbit)
    @test isnothing(cache.orbit.key)
    first_view = layers!(cache, Portrait())
    hidden = layers!(cache, Portrait(field=false, equal=false))
    @test isempty(hidden.field)
    @test hidden.orbit === first_view.orbit
    restored = layers!(cache, Portrait(nullclines=false))
    @test isempty(restored.dx) && isempty(restored.dy)
    @test restored.field === first_view.field
    for arrow in first_view.field
        x, y = (arrow[1] .+ arrow[2]) ./ 2
        u, v = velocity(x,y,1)
        dx, dy = arrow[2] .- arrow[1]
        @test u*dx + v*dy > 0 && abs(u*dy - v*dx) < 1e-12
    end
end

@testset "Coordinate scales and validation" begin
    @test parsebounds(("30", "4e2", "-80", "-25")) == (30.,400.,-80.,-25.)
    @test parsebounds(["-1e-8", "1e-8", "25", "50"]) == (-1e-8, 1e-8, 25., 50.)
    @test isnothing(parsebounds(["0", "1", "2"]))
    @test isnothing(parsebounds(["0", "1", "3", "3"]))
    @test isnothing(parsebounds(["0", "1", "-1e308", "1e308"]))
    for edit in ("", "-", "2e", "NaN", "Inf", "-Inf")
        @test isnothing(parsebounds((edit, "1", "0", "1")))
    end
    cache = Cache()
    for scale in (1e-100, 100., 1e100)
        bounds = (-scale, scale, -scale, scale)
        @test validbounds(bounds)
        p = Portrait(; bounds, λ=0., seed=(scale,0.))
        s = layers!(cache, p)
        @test !trajectory_failed(p, s)
        @test first(only(s.orbit)) == p.seed
        @test last(only(s.orbit))[1] / scale ≈ cos(24) atol=1e-5
        @test !isempty(s.field) && !isempty(s.dx) && !isempty(s.dy)
        @test all(validseed(pt) for layer in s for line in layer for pt in line)
    end
    m = floatmax(Float64)
    @test validbounds((0., m, 0., nextfloat(0.)))
    for bounds in ((0.,0.,0.,1.), (0.,1.,2.,1.), (-m,m,0.,1.), (0.,1.,-m,m),
                   (NaN,1.,0.,1.), (-Inf,1.,0.,1.), (0.,1.,0.,Inf))
        @test !validbounds(bounds)
        @test_throws ArgumentError layers!(cache, Portrait(; bounds))
    end
    for seed in ((Inf,0.), (1.,-Inf), (0.,NaN))
        @test !validseed(seed)
        @test_throws ArgumentError layers!(cache, Portrait(; seed))
    end
    @test !validseed((1.,))
    @test_throws ArgumentError layers!(cache, Portrait(λ=NaN))
end

@testset "Failed integrations are isolated and cached" begin
    cache = Cache()
    original = layers!(cache, Portrait())
    for seed in ((2e3,0.), (1e200,1.))
        p = Portrait(; seed)
        s = layers!(cache, p)
        @test trajectory_failed(p, s)
        @test isempty(s.orbit)
        @test s.field === original.field && s.dy === original.dy
        @test layers!(cache, p).orbit === s.orbit
        hidden = Portrait(; seed, trajectory=false)
        @test !trajectory_failed(hidden, layers!(cache, hidden))
    end
    @test !isempty(layers!(cache, Portrait()).orbit)
end

@testset "Expired solve budget" begin
    # Simulate a delayed step without sleeping or relying on solver speed.
    calls = 2 * PhasePortraitApp.CHECK_INTERVAL - 1
    start = time_ns() - UInt64(PhasePortraitApp.SOLVE_TIME_NS + 1)
    budget = PhasePortraitApp.SolveBudget(1., calls, start)
    @test_throws PhasePortraitApp.IntegrationFailure PhasePortraitApp.oscillator!(
        zeros(2), [1., 0.], budget, 0.)
end

@testset "Editable final time" begin
    @test Portrait().final_time == 24.0
    @test parse_final_time("2.5e1") == 25.
    for text in ("", "1e", "-1", "0", "Inf", "NaN")
        @test isnothing(parse_final_time(text))
    end
    cache = Cache()
    for t in (-1., 0., NaN, Inf)
        @test_throws ArgumentError layers!(cache, Portrait(final_time=t))
    end
    initial = layers!(cache, Portrait(λ=0.))
    for t in (0.005, π/2, 30.125, 150.)
        p = Portrait(λ=0., final_time=t)
        s = layers!(cache, p)
        @test s.field === initial.field && s.dy === initial.dy
        @test s.orbit !== initial.orbit
        @test layers!(cache, p).orbit === s.orbit
        orbit = only(s.orbit)
        @test 2 <= length(orbit) <= 6001
        @test collect(last(orbit)) ≈ [2cos(t), -2sin(t)] atol=5e-5
    end
end

@testset "Grid density, parameter limits and equilibria" begin
    @test parse_limits("-2", "7.5") == (-2., 7.5)
    for limits in (("", "5"), ("1", "1"), ("3", "-1"), ("0", "Inf"))
        @test isnothing(parse_limits(limits...))
    end
    cache = Cache()
    initial = layers!(cache, Portrait())
    for density in (5, 14, 41)
        s = layers!(cache, Portrait(; density))
        @test length(s.field) == density^2 - isodd(density)
        @test s.orbit === initial.orbit && s.dx === initial.dx && s.dy === initial.dy
    end
    @test_throws ArgumentError layers!(cache, Portrait(density=0))
    for λ in (-2., 0., 6.)
        point = only(fixedpoints(Portrait(; λ)))
        @test point == (0., 0.)
        @test velocity(point..., λ) == (0., 0.)
    end
end

@testset "Orbit selection and caching" begin
    cache = Cache()
    p = Portrait()
    seeds = Point[p.seed]
    first_orbit = only(layers!(cache, p, seeds).orbit)
    push!(seeds, (1., -1.))
    pair = layers!(cache, p, seeds)
    @test first.(pair.orbit) == seeds
    @test first(pair.orbit) === first_orbit
    @test layers!(cache, Portrait(density=12), seeds).orbit === pair.orbit
    @test isempty(layers!(cache, Portrait(trajectory=false), seeds).orbit)
    @test layers!(cache, p, seeds).orbit === pair.orbit
    changed = layers!(cache, Portrait(λ=0.), seeds)
    @test first.(changed.orbit) == seeds && first(changed.orbit) !== first_orbit
    shortened = layers!(cache, Portrait(λ=0., final_time=1.), seeds)
    @test length.(shortened.orbit) == [51, 51]
    empty!(seeds)
    cleared = layers!(cache, p, seeds)
    @test isempty(cleared.orbit) && isempty(cache.solutions)
    @test !trajectory_failed(p, cleared, 0)
    mixed = layers!(cache, p, Point[p.seed, (1e200,1.)])
    @test length(mixed.orbit) == 1 && trajectory_failed(p, mixed, 2)
end

include("../apps/orbits.jl")

@testset "Orbit selection in display pixels" begin
    bounds = (-5.,5.,-1.,1.)
    seeds = Point[(-4.,0.), (-4.,0.1)]
    series = [(Point[(-10.,0.), (10.,0.)], 1), (Point[(-4.,0.1), (4.,0.1)], 2)]
    hit(point; dots=false) = nearest_orbit(series, seeds, dots, bounds, 500., 200., point)
    @test hit((0.,-0.06)) == 1 # between distant samples on a clipped segment
    @test hit((0.,-0.08)) == 0
    touch(point) = nearest_orbit(series, seeds, true, bounds, 500., 200., point, 18.)
    @test touch((0.,-0.14)) == 1
    @test touch((0.,-0.19)) == 0
    @test touch((-3.8,0.09)) == 2 # closer line wins outside the dot itself
    @test touch((-3.8,0.01)) == 1
    @test hit((0.,0.06)) == 2
    @test hit((-4.,0.06); dots=true) == 2
    @test hit((4.16,0.1)) == 0 # beyond the endpoint
    @test nearest_orbit([(Point[(6.,0.), (8.,0.)], 1)], seeds, false, bounds,
                        500.,200.,(5.,0.)) == 0
    @test nearest_orbit([(Point[(0.,0.), (0.,0.)], 1)], seeds, false, bounds,
                        500.,200.,(0.,0.)) == 0
    @test nearest_orbit([], seeds, true, bounds, 500.,200.,seeds[1]) == 1
end

@testset "Forward arrows and orbit colors" begin
    p = Portrait(λ=0.)
    cache = Cache()
    path = only(layers!(cache, p).orbit)
    indices = arrow_indices(path, p.bounds)
    @test 2 <= length(indices) <= 6
    @test any(i -> path[i][2] > 0, indices)
    @test any(i -> path[i][2] < 0, indices)
    for i in indices
        x, y = path[i]
        dx, dy = path[i] .- path[i-1]
        @test dx*y - dy*x > 0
    end
    @test isempty(arrow_indices(fill((0.,0.), 100), p.bounds))
    @test isempty(arrow_indices(path, (5.,6.,5.,6.)))
    seeds = Point[(1.,0.), (1e200,1.), (1.,1.), (2.,0.)]
    layers!(cache, Portrait(), seeds)
    @test last.(collect(indexed_orbits(cache, seeds))) == [1,3,4]
    series = collect(visible_orbits(cache, seeds, (:blue, :green, :purple)))
    @test last.(series) == [:blue, :purple, :blue]
end

@testset "Editable equations and parameters" begin
    counts = Dict("Duffing oscillator"=>3, "Nine equilibria"=>9, "Two-species populations"=>4)
    for example in EXAMPLES
        system = PlanarSystem(example.rhs)
        @test system.names == [p.name for p in example.params]
        p = Portrait(system=with_parameters(system, [q.value for q in example.params]))
        @test !isempty(layers!(Cache(), p).orbit)
        @test length(fixedpoints(p)) == get(counts, example.name, 1)
    end
    system = PlanarSystem(("a*x + β*sin(y) - a", "β*y + rate_2*cos(pi)"))
    @test system.names == ["a", "β", "rate_2"]
    @test velocity(3., 0., with_parameters(system, (2, 3, 4))) == (4., -4.)
    @test_throws ArgumentError with_parameters(system, (2,))
    kept = Parameter("β", 3, -1, 8)
    @test parameter_settings(system, [kept, Parameter("old", 0, 0, 1)]) ==
        [Parameter("a", 1, -5, 5), kept, Parameter("rate_2", 1, -5, 5)]
    for invalid in ("", "x+", "a=1", "run(x)", "x.y", "sin(x,y)", "sin", "NaN",
                    "Inf", "exit()", "log()", "x;y", "@time x", "x[1]", "x"^257)
        @test_throws ArgumentError PlanarSystem(("x", invalid))
    end
    @test isnan(first(velocity(-1., 0., PlanarSystem(("sqrt(x)", "y")))))
    @test isempty(fixedpoints(Portrait(system=PlanarSystem(("1", "x")))))
    @test isempty(fixedpoints(Portrait(system=PlanarSystem(("x", "x")))))
    cache = Cache()
    old = nothing
    for (rhs, k) in [(("x-k", "-y-1"), 1.), (("x-k", "-y-1"), 2.), (("k-x", "y+1"), 2.)]
        p = Portrait(system=with_parameters(PlanarSystem(rhs), [k]), final_time=0.2)
        current = layers!(cache, p)
        @test only(fixedpoints(p, cache)) == (k, -1.)
        @test layers!(cache, p) === current
        if old !== nothing
            @test all(a !== b for (a, b) in zip(old, current))
        end
        old = current
    end
end

include("parser.jl")

include("bifurcation.jl")

include("stability.jl")

include("manifolds.jl")

@testset "Escaping trajectories and population dynamics" begin
    cache = Cache()
    system = PlanarSystem(EXAMPLES[6].rhs)
    seeds = Point[(x,y) for x in (-1.5,1.5) for y in (-1.5,1.5)]
    for direction in DIRECTIONS
        p = Portrait(; system, direction, field=false, nullclines=false)
        paths = layers!(cache, p, seeds).orbit
        @test length(paths) == (direction == :both ? 8 : 4)
        @test cache.truncated == Set(seeds)
        @test paths === layers!(cache, p, seeds).orbit
        for seed in seeds, path in cache.solutions[seed]
            @test length(path) > 2 && all(validseed, path)
            if first(path) == seed
                @test abs(last(path)[2]) > p.bounds[4]
                @test sign(last(path)[2]) == sign(seed[2])
            else
                @test last(path) == seed && abs(first(path)[1]) > p.bounds[2]
            end
        end
    end
    p = Portrait(; system, seed=(1.5,6.), bounds=(-8.,8.,-8.,8.))
    @test last(only(layers!(cache, p).orbit))[2] > 8
    layers!(cache, p, Point[])
    @test isempty(cache.truncated)
    ex = EXAMPLES[7]
    @test all(p.lo < 0 < p.hi for p in ex.params)
    model = with_parameters(PlanarSystem(ex.rhs), [-2.,1.,-3.,4.,-2.,-1.])
    @test velocity(2.,3.,model) == (10.,33.)
end
include("scalar.jl")
