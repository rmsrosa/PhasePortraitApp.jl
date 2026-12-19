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
