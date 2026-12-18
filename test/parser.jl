@testset "Arithmetic precedence and literals" begin
    x, y = 2., -0.5
    for (source, expected) in [
        ("-x^2", -x^2), ("(-x)^2", (-x)^2), ("2^-2", 2.0^(-2)),
        ("x^-2^2", x^(-2^2)), ("2^3^2", 512.), ("+x * -y", -x*y),
        ("1 - 2 - 3", -4.), ("16 / 4 / 2", 2.), ("2/4*x", 2/4*x),
        ("1/2x", 1/(2*x)), ("-2x^2", -2*x^2), ("2^3y", 2^(3*y)),
        ("(x+1)y", (x+1)*y), ("sin(x)cos(y)", sin(x)*cos(y)), ("x/(y+2)x", x/((y+2)*x)),
        ("2(x+1)^2", 2*(x+1)^2), ("2exp(y)", 2*exp(y)), ("2π", 2π),
        ("  1_000.0_5  ", 1000.05), (".5", 0.5), ("2.", 2.),
        ("1.e2", 100.), ("-2.5E-3", -0.0025), ("1e+2x", 100*x),
        ("1f-3", Float64(1f-3)), ("0.1234567890123456789", 0.1234567890123456789),
        ("1e-250", 1e-250), ("1e250", 1e250), ("pi - π", 0.),
        ("sqrt(abs(y))", sqrt(abs(y))), ("sin(pi/2) + cos(0)", 2.),
        ("tanh(x) + tan(y)", tanh(x)+tan(y)), ("log(exp(y))", log(exp(y)))
    ]
        system = PlanarSystem((source, "y"))
        @test isempty(system.names)
        @test velocity(x, y, system) == (expected, y)
    end
    @test isnan(first(velocity(x, y, PlanarSystem(("y^.5", "0")))))
end

@testset "Identifiers, ordering and bounds" begin
    s = PlanarSystem(("λ*x + β_2*y - λ", "2β_2 + δ₁*pi + xrate + _k"))
    @test s.names == ["λ", "β_2", "δ₁", "xrate", "_k"]
    @test velocity(2., -0.5, with_parameters(s, 1:5)) == (0., 4 + 3π + 4 + 5)
    @test PlanarSystem(("λ"^256, "0")).names == ["λ"^256]
    @test PlanarSystem(("("^64 * "x" * ")"^64, "0")).terms[1].op == :x
    for invalid in (" ", "+", ")", "(y", "()", "x)", "x y", "-x y", "(x)(y)", "2 x", "x(2)", "a(b)",
                    "x * / y", "x***y", "x//y", "x^", "2^^3", "3..2", ".", ".e2",
                    "1.0.1", "1e", "1e-", "1E+", "1e309", "0x10", "1__0", "2_",
                    "sin()", "cos x", "tan(1,2)", "foo(y)", "Inf", "NaN", "nothing",
                    "missing", "true", "false", "begin", "return", "x.y", "x[1]",
                    "x=1", "x;1", "x#comment", "x\ny", "x\0", "Base.sin(x)",
                    "@eval x", "`cmd`", "λ"^257, "("^65 * "x" * ")"^65)
        @test_throws ArgumentError PlanarSystem(("x", invalid))
    end
end
