@testset "Planar linearization" begin
    origin = (0., 0.)
    analyze(rhs) = linearization(Portrait(system=PlanarSystem(rhs)), origin)
    eq = analyze(("-x-y", "x-y"))
    @test eq.kind == :stable_focus
    @test collect(eq.jacobian) ≈ [-1., -1., 1., -1.]
    @test collect(eq.eigenvalues) ≈ [-1+im, -1-im]
    @test analyze(("x-y", "x+y")).kind == :unstable_focus
    @test analyze(("-x", "-2*y")).kind == :stable_node
    @test analyze(("x", "2*y")).kind == :unstable_node
    @test analyze(("x", "-y")).kind == :saddle
    @test analyze(("y", "-x")).kind == :nonhyperbolic
    @test analyze(("x^2", "-y")).kind == :nonhyperbolic
    @test analyze(("abs(x)", "-y")).kind == :inconclusive
    @test analyze(("sqrt(x)", "y")).kind == :inconclusive
    for scale in ("1e-200", "1e200")
        @test analyze(("$scale*x", "-$scale*y")).kind == :saddle
    end
    cache = Cache()
    p = Portrait(system=PlanarSystem(("x-x^3", "y^3-y")))
    eqs = equilibria!(cache, p)
    @test count(e -> e.kind == :stable_node, eqs) == 2
    @test count(e -> e.kind == :unstable_node, eqs) == 2
    @test count(e -> e.kind == :saddle, eqs) == 5
    @test equilibria!(cache, Portrait(system=p.system, field=false)) === eqs
    tight = Portrait(system=p.system, bounds=(-0.5,0.5,-0.5,0.5))
    @test only(equilibria!(cache, tight)).kind == :saddle
    @test only(equilibria!(cache, Portrait(λ=0.))).kind == :nonhyperbolic
    @test only(equilibria!(cache, Portrait(λ=1.))).kind == :unstable_focus
end

@testset "Connected branches and independent slices" begin
    for (rhs, counts) in (("λ-x^2", (1,1)), ("λ*x-x^3", (3,1)), ("λ*x-x^2", (2,2)),
                          ("λ*x+x^3-x^5", (3,3)), ("x-0.123+0*λ", (0,1)))
        b = Bifurcation(rhs)
        paths = branches!(b)
        @test (length(paths.stable), length(paths.unstable)) == counts
        for group in (paths.stable,paths.unstable), path in group
            @test length(path) > 20
            @test all(maximum(abs, path[i] .- path[i-1]) <= 0.010001 for i in 2:length(path))
        end
    end
    b = Bifurcation("λ*x+x^3-x^5")
    paths = branches!(b)
    diagram = diagram!(b)
    s = diagram_slice!(b, -0.103)
    @test length(s.stable) == 3 && length(s.unstable) == 2
    @test all(p == -0.103 && abs(p*x+x^3-x^5) < 1e-8 for (p,x) in [s.stable; s.unstable])
    @test diagram_slice!(b, -0.103) === s
    @test length(diagram_slice!(b, -0.3).stable) == 1
    @test branches!(b) === paths && diagram!(b) === diagram
    @test_throws ArgumentError diagram_slice!(b, NaN)
    @test_throws ArgumentError diagram_slice!(b, 10.)
    @test set_diagram!(b, (-1.,1.,-0.3,0.3), [0.])
    @test branches!(b) !== paths
    @test isempty(diagram_slice!(b, -0.103).unstable)
    pole = branches!(Bifurcation("1/(x-λ-0.001)"))
    @test isempty(pole.stable) && isempty(pole.unstable)
end

@testset "Arrows on the visible arc" begin
    bounds = (0., 1., 0., 1.)
    steps = arrow_steps(Point[(-1.,0.), (0.1,0.), (0.12,0.), (2.,0.)], bounds, 3)
    @test [q[1] for (_,q) in steps] ≈ [0.25,0.5,0.75]
    @test all(p[1] < q[1] for (p,q) in steps)
    @test isempty(arrow_steps(Point[(0.,0.),(0.,0.)],bounds,3))
    @test isempty(arrow_steps(Point[(2.,0.),(2.,1.)],bounds,3))
end
