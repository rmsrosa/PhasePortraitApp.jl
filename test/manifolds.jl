@testset "Time direction and forward-pointing arrows" begin
    cache = Cache()
    seed = (0.5, 1.)
    system = PlanarSystem(("x", "-y"))
    params = (; seed, system, final_time=1.0)
    forward = layers!(cache, Portrait(; params...))
    back = Portrait(; params..., direction=:backward)
    backward = layers!(cache, back)
    path = only(backward.orbit)
    @test last(path) == seed
    @test collect(first(path)) ≈ [0.5/exp(1),exp(1)] rtol=1e-6
    @test backward.field === forward.field && backward.dx === forward.dx
    @test layers!(cache, back).orbit === backward.orbit
    both = Portrait(; params..., direction=:both)
    pair = layers!(cache, both)
    @test pair.orbit == [path, only(forward.orbit)]
    @test !trajectory_failed(both, pair)
    for line in pair.orbit, placement in 1:3
        steps = arrow_steps(line, both.bounds, 3, placement)
        @test !isempty(steps)
        @test all(x < u && y > v for ((x,y),(u,v)) in steps)
    end
    joined, color = only(visible_orbits(cache, Point[seed], (:blue,), 3))
    @test color == :blue && first(joined) == first(path)
    @test last(only(arrow_steps(joined, both.bounds, 3, 3))) == last(only(forward.orbit))
    @test length(cache.solutions[seed]) == 2
    other = (1., 0.25)
    seeds = Point[seed, other]
    expanded = layers!(cache, both, seeds)
    @test length(expanded.orbit) == 4
    @test expanded.orbit[1] === pair.orbit[1]
    @test last.(collect(visible_orbits(cache, seeds, (:a,:b)))) == [:a,:a,:b,:b]
    @test layers!(cache, Portrait(; params...)).orbit == forward.orbit
    @test_throws ArgumentError layers!(cache, Portrait(direction=:unknown))
    # Reverse time sends x to negative values outside the logarithm's domain.
    p = Portrait(system=PlanarSystem(("1", "log(x)")), seed=(0.5,0.), direction=:both,
                 final_time=1., nullclines=false, field=false)
    partial = layers!(cache, p)
    @test trajectory_failed(p, partial) && first(only(partial.orbit)) == p.seed
end

@testset "Saddle eigendirections and manifold cache" begin
    cache = Cache()
    system = PlanarSystem(("x", "-y"))
    p = Portrait(; system)
    m = manifolds!(cache, p)
    @test !m.incomplete
    @test length(m.stable) == length(m.unstable) == 2
    @test all(path -> last(path) == (0.,0.) && all(iszero, first.(path)), m.stable)
    @test all(path -> first(path) == (0.,0.) && all(iszero, last.(path)), m.unstable)
    @test prod(first(path)[2] for path in m.stable) < 0
    @test prod(last(path)[1] for path in m.unstable) < 0
    for (group, stable) in ((m.stable,true), (m.unstable,false)), path in group
        steps = arrow_steps(path, p.bounds, 3)
        @test length(steps) == 3
        @test all((hypot(a...) > hypot(b...)) == stable for (a,b) in steps)
    end
    @test manifolds!(cache, Portrait(; system, direction=:both, final_time=5., density=11)) === m
    @test isnothing(cache.orbit.key)
    zoom = Portrait(; system, bounds=(-0.2,0.2,-0.3,0.3))
    @test manifolds!(cache, zoom) !== m
    @test_throws ArgumentError manifolds!(cache, Portrait(bounds=(0.,0.,0.,1.)))
    for value in (1e-6, 1., 1e6)
        # Rotated saddle with rates ±value and eigenspaces y = ±x.
        rotated = with_parameters(PlanarSystem(("k*y", "k*x")), [value])
        r = manifolds!(cache, Portrait(system=rotated))
        @test !r.incomplete && length(r.stable) == length(r.unstable) == 2
        @test all(abs(x+y) < 1e-7 for path in r.stable for (x,y) in path)
        @test all(abs(x-y) < 1e-7 for path in r.unstable for (x,y) in path)
    end
    # The unstable branch bends away from its tangent, following y = x².
    nonlinear = PlanarSystem(("x", "3*x^2-y"))
    curved = manifolds!(cache, Portrait(system=nonlinear))
    @test length(curved.unstable) == 2
    @test all(abs(y-x^2) < 1e-5 for path in curved.unstable for (x,y) in path)
    @test all(abs(last(path)[2]) >= 4 for path in curved.unstable)
    for rhs in (("-x","-y"), ("y","-x"), ("x","y"))
        empty = manifolds!(cache, Portrait(system=PlanarSystem(rhs)))
        @test isempty(empty.stable) && isempty(empty.unstable) && !empty.incomplete
    end
end

@testset "Time direction on a scalar slice" begin
    b = Bifurcation("λ*x-x^3")
    seed = (1.,0.25)
    seeds = Point[seed]
    forward = only(diagram_orbits!(b, seeds))
    past = only(diagram_orbits!(b, seeds, :backward))
    @test first(past.path)[2] ≈ 0.06 && last(past.path) == seed
    @test issorted(last.(past.path)) && past.duration > 0
    both = diagram_orbits!(b, seeds, :both)
    @test only(both).path == [past.path[1:end-1]; forward.path]
    @test only(both).duration ≈ past.duration + forward.duration
    @test diagram_orbits!(b, seeds, :both) === both
    @test only(diagram_orbits!(b, Point[(1.,1.)], :both)).path == [(1.,1.)]
    @test_throws ArgumentError diagram_orbits!(b, seeds, :unknown)
end
