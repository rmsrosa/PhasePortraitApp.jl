export EXAMPLES, PlanarSystem, parameter_settings, Parameter, with_parameters

struct Parameter
    name::String
    value::Float64
    lo::Float64
    hi::Float64
end

const EXAMPLES = [
    (name="Van der Pol oscillator", rhs=("y", "λ*(1-x^2)*y-x"),
     params=[Parameter("λ", 1, 0, 5)]),
    (name="Damped pendulum", rhs=("y", "-sin(x)-b*y"),
     params=[Parameter("b", 0.3, -1, 2)]),
    (name="Duffing oscillator", rhs=("y", "a*x-b*x^3-c*y"),
     params=[Parameter("a", 1, -2, 2), Parameter("b", 1, 0, 3), Parameter("c", 0.3, -1, 2)]),
    (name="Hopf normal form", rhs=("a*x-y-x*(x^2+y^2)", "x+a*y-y*(x^2+y^2)"),
     params=[Parameter("a", 1, -2, 2)]),
    (name="Linear saddle", rhs=("x", "-y"), params=Parameter[]),
    (name="Nine equilibria", rhs=("x-x^3", "y^3-y"), params=Parameter[]),
    (name="Two-species populations", rhs=("(λ-a*x-b*y)*x", "(μ-c*x-d*y)*y"),
     params=[Parameter("λ", 2, -5, 5), Parameter("a", 1, -5, 5), Parameter("b", 0.5, -5, 5),
             Parameter("μ", 2, -5, 5), Parameter("c", 0.5, -5, 5), Parameter("d", 1, -5, 5)]),
]

# Translate syntax into a small arithmetic tree. Never evaluate Julia code.
struct Term
    op::Symbol
    number::Float64
    index::Int
    args::Vector{Term}
end

include("parser.jl")

struct PlanarSystem
    rhs::NTuple{2,String}
    terms::NTuple{2,Term}
    names::Vector{String}
    values::Vector{Float64}
    timed::Bool
end

function PlanarSystem(rhs::NTuple{2,String})
    names = String[]
    terms = (parse_equation(rhs[1], names), parse_equation(rhs[2], names))
    return PlanarSystem(rhs, terms, names, ones(length(names)), false)
end

const DEFAULT_SYSTEM = PlanarSystem(first(EXAMPLES).rhs)

function parameter_settings(system, previous)
    return map(system.names) do name
        i = findfirst(p -> p.name == name, previous)
        isnothing(i) ? Parameter(name, 1, -5, 5) : previous[i]
    end
end

function with_parameters(system, values)
    length(values) == length(system.names) || throw(ArgumentError("Wrong parameter count."))
    return PlanarSystem(system.rhs, system.terms, system.names, Float64[values...], system.timed)
end

function evaluate(t, x, y, values)::Float64
    op = t.op
    op == :literal && return t.number
    op == :x && return x
    op == :y && return y
    op == :parameter && return values[t.index]
    a = evaluate(t.args[1], x, y, values)
    if op == :+ || op == :*
        for i in 2:length(t.args)
            b = evaluate(t.args[i], x, y, values)
            a = op == :+ ? a + b : a * b
        end
        return a
    elseif length(t.args) == 2
        b = evaluate(t.args[2], x, y, values)
        op == :- && return a - b
        op == :/ && return a / b
        return a < 0 && !isinteger(b) ? NaN : a^b
    end
    op == :- && return -a
    op == :abs && return abs(a)
    op == :sqrt && return a >= 0 ? sqrt(a) : NaN
    op == :log && return a > 0 ? log(a) : NaN
    op == :exp && return exp(a)
    op == :tanh && return tanh(a)
    isfinite(a) || return NaN
    op == :sin && return sin(a)
    op == :cos && return cos(a)
    return tan(a)
end

function velocity(x, y, system::PlanarSystem)
    system.rhs == DEFAULT_SYSTEM.rhs && return velocity(x, y, only(system.values))
    return (evaluate(system.terms[1], x, y, system.values),
            evaluate(system.terms[2], x, y, system.values))
end
