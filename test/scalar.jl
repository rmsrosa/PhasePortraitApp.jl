@testset "Phase line" begin
    cache = LineCache()
    line(rhs) = phase_line!(cache, Portrait(system=scalar_system(rhs),bounds=(-2.,2.,-2.,2.)))
    cubic = line("x-x^3")
    @test first.(cubic.roots) == [-1,0,1]
    @test length(cubic.orbits) == 4
    edges = [-2.,-1.,0.,1.,2.]
    for (i,segment) in enumerate(cubic.orbits)
        start, tip = first.(segment)
        @test edges[i] < min(start,tip) < max(start,tip) < edges[i+1]
        @test (tip-start)*(start-start^3) > 0
    end
    @test cubic === line("x-x^3")
    @test first.(line("(x-0.123)^2").roots) ≈ [0.123]
    @test first.(line("sin(π*x)").roots) ≈ [-2.,-1.,0.,1.,2.]
    @test length(line("1").orbits) == 1
    @test isempty(line("0").orbits)
    @test isempty(line("1/(x-0.21)").roots)
    @test length(line("1/(x-0.21)").graph) == 2
    @test length(line("x^2-4").orbits) == 1
    @test_throws ArgumentError scalar_system("t-x")
    @test_throws ArgumentError scalar_system("x+y")
end

@testset "Time-dependent scalar equations" begin
    s = scalar_system("sin(t)-a*x",true)
    @test s.names == ["a"]
    @test velocity(0.,1.,s) == (1.,-1.)
    @test time_levels(s,0.,1.) == (-1.,2.)
    @test time_levels(scalar_system("x^2+t^2",true),-2.,-1.) == (5.,-14.)
    @test time_levels(scalar_system("x^2",true),0.,0.) == (0.,0.)
    @test_throws ArgumentError scalar_system("y+t",true)
    @test scalar_system("theta*t+xt",true).names == ["theta","xt"]
    for expr in ("exp(t)*cos(x)", "x^t", "log(x)/sqrt(t)", "tanh(t-x)", "abs(x)+tan(t)")
        sys = scalar_system(expr,true)
        t,x,h = 0.3,1.2,1e-6
        f,g = time_levels(sys,t,x)
        @test g ≈ (velocity(t+h,x+h*f,sys)[2]-velocity(t-h,x-h*f,sys)[2])/(2h) rtol=1e-6
    end
    cache = Cache()
    p = Portrait(system=scalar_system("t-x",true), bounds=(-2.,2.,-2.,2.), direction=:both,
                 final_time=1., seed=(0.,0.))
    layers = layers!(cache,p)
    @test !isempty(layers.dx) && !isempty(layers.dy)
    @test all(abs(t-x)<1e-8 for path in layers.dx for (t,x) in path)
    @test all(abs(t-x-1)<1e-8 for path in layers.dy for (t,x) in path)
    @test all(path[2][1] > path[1][1] for path in layers.field)
    @test length(layers.orbit) == 2
    for path in layers.orbit
        @test issorted(first.(path))
        @test all(abs(x-(t-1+exp(-t))) < 2e-6 for (t,x) in path)
    end
    @test layers!(cache,p).dy === layers.dy
    for (expr,offset) in (("t^2",0.),("(t-0.123)^2",0.123))
        s = layers!(cache,Portrait(system=scalar_system(expr,true),trajectory=false))
        @test maximum(abs(t-offset) for (t,x) in only(s.dx)) < 1e-8
    end
    s = layers!(cache,Portrait(system=scalar_system("t^3",true),trajectory=false))
    @test maximum(abs(t) for (t,x) in only(s.dy)) < 1e-8
    s = layers!(cache,Portrait(system=scalar_system("x+sqrt(t)",true),trajectory=false))
    @test !isempty(s.dx) && all(t >= 0 for path in s.dx for (t,x) in path)
    @test !isempty(s.dy) && all(t >= 0 for path in s.dy for (t,x) in path)
end
