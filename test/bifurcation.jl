@testset "Scalar bifurcation diagrams" begin
    @test_throws ArgumentError Bifurcation("x^2")
    @test_throws ArgumentError Bifurcation("a+x+y")
    @test_throws ArgumentError Bifurcation("sin(")
    b = Bifurcation()
    d = diagram!(b)
    @test diagram!(b) === d
    @test !d.truncated
    @test (0., 0.) in d.inconclusive
    @test (-1., 0.) in d.stable
    @test (1., 0.) in d.unstable
    @test (1., 1.) in d.stable && (1., -1.) in d.stable
    @test all(abs(λ*x-x^3) < 1e-8 && λ < 3x^2 for (λ,x) in d.stable)
    @test all(abs(λ*x-x^3) < 1e-8 && λ > 3x^2 for (λ,x) in d.unstable)
    fold = diagram!(Bifurcation("λ-x^2"))
    @test (0., 0.) in fold.inconclusive
    @test all(p >= 0 && x > 0 && abs(p-x^2) < 1e-8 for (p,x) in fold.stable)
    @test all(p >= 0 && x < 0 && abs(p-x^2) < 1e-8 for (p,x) in fold.unstable)
    trans = diagram!(Bifurcation("x*(λ-x)"))
    @test (-1., -1.) in trans.unstable && (1., 1.) in trans.stable
    @test (-1., 0.) in trans.stable && (1., 0.) in trans.unstable
    tangent = diagram!(Bifurcation("(x-0.1234)^2*(λ^2+1)"))
    @test length(tangent.inconclusive) == 401
    pole = diagram!(Bifurcation("1/(x-λ-0.1234)"))
    @test isempty(pole.stable) && isempty(pole.unstable) && isempty(pole.inconclusive)
    b = Bifurcation("λ*x-a")
    @test set_diagram!(b, (-5., 5., -3., 3.), [0., 1.5])
    d = diagram!(b)
    @test !isempty(d.stable) && all(abs(p*x-1.5) < 1e-8 for (p,x) in d.stable)
    @test !set_diagram!(b, (1., 1., -3., 3.), [0., 1.])
    @test !set_diagram!(b, (-5., 5., -3., 3.), [0., NaN])
    @test diagram!(b) === d
    @test_throws ArgumentError select_sweep!(b, 0)
    select_sweep!(b, 2)
    @test diagram_bounds(b) == (-2., 2., -3., 3.)
    @test set_diagram!(b, (-2., 2., -3., 3.), [-2., 0.])
    d = diagram!(b)
    @test isempty(d.unstable) && !isempty(d.stable)
    @test all(abs(-2x-p) < 1e-8 for (p,x) in d.stable)
    c = Bifurcation("a-λ*x", b)
    @test c.sweep == 1 && c.settings[2].value == -2
    select_sweep!(c, 2)
    @test diagram_bounds(c) == (-5., 5., -3., 3.)
    @test c.settings[1].value == 1.5
end

@testset "Vertical direction fields and forward orbits" begin
    b = Bifurcation("λ-x")
    d = diagram!(b)
    field = diagram_field!(b, 9)
    @test !isempty(field) && diagram_field!(b, 9) === field
    @test all(field) do path
        p, x = path[1]
        q, y = path[2]
        p == q && sign(y-x) == sign(p-x) == sign(p-y) != 0
    end
    @test length(diagram_field!(b, 15)) > length(field)
    @test_throws ArgumentError diagram_field!(b, 0)
    @test_throws ArgumentError diagram_orbits!(b, Point[(NaN, 1.)])

    seeds = Point[(0.7, -1.5)]
    orbits = diagram_orbits!(b, seeds)
    up = only(orbits)
    @test diagram_orbits!(b, seeds) === orbits
    @test first(up.path) == first(seeds)
    @test all(p == 0.7 for (p,x) in up.path) && issorted(last.(up.path))
    @test last(up.path)[2] ≈ 0.64
    @test up.duration ≈ log(2.2/0.06) rtol=5e-5
    push!(seeds, (-0.3, 1.5), (0., 0.))
    same, down, still = diagram_orbits!(b, seeds)
    @test up.path === same.path
    @test issorted(last.(down.path); rev=true) && last(down.path)[2] ≈ -0.24
    @test down.duration ≈ log(1.8/0.06) rtol=5e-5
    @test still.path == [last(seeds)] && still.duration == 0
    @test diagram!(b) === d
    @test isempty(diagram_orbits!(b, Point[]))

    # Follow the clicked slice even between diagram columns. A double root
    # is a barrier despite the equal signs on its two sides.
    fold = Bifurcation("λ-x^2")
    orbit(p,x) = only(diagram_orbits!(fold, Point[(p,x)]))
    @test last(orbit(0.357, 0.).path)[2] ≈ sqrt(0.357)-0.06
    @test last(orbit(0., 1.37).path)[2] ≈ 0.06 atol=1e-8
    @test last(orbit(-1., 1.).path) == (-1., -2.)
    @test last(orbit(1., -1.5).path) == (1., -2.)
    @test 0.99 < last(orbit(1., 0.99).path)[2] < 1.
    invalid = only(diagram_orbits!(Bifurcation("sqrt(x)+λ"), Point[(1.,-1.)]))
    @test length(invalid.path) == 1 && isnan(invalid.duration)
    pole = only(diagram_orbits!(Bifurcation("1/(λ-x)"), Point[(0.123,-1.)]))
    @test last(pole.path)[2] < 0.123

    b = Bifurcation("a*(λ-x)")
    select_sweep!(b, 2)
    seeds = Point[(1.,0.)]
    up = only(diagram_orbits!(b, seeds))
    field = diagram_field!(b, 9)
    @test set_diagram!(b, diagram_bounds(b), [-2.,0.])
    @test diagram_field!(b, 9) !== field
    @test last(only(diagram_orbits!(b, seeds)).path)[2] == -2.
    @test set_diagram!(b, (-2.,2.,-1.,1.), [1.,0.])
    @test last(only(diagram_orbits!(b, seeds)).path)[2] ≈ 0.97
    @test last(up.path)[2] ≈ 0.94
    select_sweep!(b, 1)
    @test only(diagram_orbits!(b, seeds)).path !== up.path
    for scale in (1e-50, 1e50)
        @test set_diagram!(fold, (-1.,1.,-scale,scale), [0.])
        @test last(orbit(0.,scale).path)[2] ≈ 0.03scale rtol=1e-6
    end
end
