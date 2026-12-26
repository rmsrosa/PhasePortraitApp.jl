# Parse directly into Term. User-provided identifiers stay strings: only the
# fixed operators and function names below can become operation tags.
const FUNCTIONS = (("sin", :sin), ("cos", :cos), ("tan", :tan), ("tanh", :tanh),
                   ("exp", :exp), ("log", :log), ("sqrt", :sqrt), ("abs", :abs))
const RESERVED = ("Inf", "NaN", "true", "false", "nothing", "missing", "begin",
                  "end", "if", "else", "elseif", "for", "while", "do", "let",
                  "return", "break", "continue", "try", "catch", "finally",
                  "function", "macro", "quote", "struct", "module", "baremodule",
                  "using", "import", "export", "local", "global", "const")

mutable struct EquationParser
    source::String
    pos::Int
    names::Vector{String}
    coordinates::Symbol
end

current(p, pos=p.pos) = pos > ncodeunits(p.source) ? '\0' : p.source[pos]
advance!(p) = (p.pos = nextind(p.source, p.pos))
name_start(c) = isletter(c) || c == '_'

function spaces!(p)
    while current(p) == ' '
        advance!(p)
    end
end

function digits!(p)
    start = p.pos
    while isdigit(current(p))
        advance!(p)
        if current(p) == '_'
            advance!(p)
            isdigit(current(p)) || throw(ArgumentError("Expected a digit."))
        end
    end
    return p.pos != start
end

function number!(p)
    start = p.pos
    integer = digits!(p)
    if p.source[start] == '0' && p.pos == start+1 && current(p) in ('x', 'o', 'b')
        throw(ArgumentError("Use decimal literals."))
    end
    if current(p) == '.'
        advance!(p)
        fraction = digits!(p)
        integer || fraction || throw(ArgumentError("Expected a number."))
        if !fraction && !(current(p) in (' ', ')', 'e', 'E', 'f', '\0'))
            throw(ArgumentError("Add a digit after the dot."))
        end
    end
    # Distinguish an exponent from the beginning of a name, e.g. 2exp(x).
    marker = current(p)
    single = false
    if marker in ('e', 'E', 'f')
        following = current(p, p.pos+1)
        if isdigit(following) || following in ('+', '-') || (marker != 'f' && !name_start(following))
            single = marker == 'f'
            advance!(p)
            current(p) in ('+', '-') && advance!(p)
            digits!(p) || throw(ArgumentError("Expected exponent digits."))
        end
    end
    token = replace(p.source[start:prevind(p.source, p.pos)], "_" => "")
    value = single ? tryparse(Float32, replace(token, 'f' => 'e')) : tryparse(Float64, token)
    !isnothing(value) && isfinite(value) || throw(ArgumentError("Invalid number."))
    return Term(:literal, value, 0, Term[])
end

function group!(p, depth)
    advance!(p)
    arg = expression!(p, 1, depth+1)
    current(p) == ')' || throw(ArgumentError("Expected a closing parenthesis."))
    advance!(p)
    return arg
end

function identifier!(p, depth)
    start = p.pos
    while name_start(current(p)) || isnumeric(current(p))
        advance!(p)
    end
    name = p.source[start:prevind(p.source, p.pos)]
    for (label, tag) in FUNCTIONS
        if name == label
            current(p) == '(' || throw(ArgumentError("Use function parentheses."))
            return Term(tag, 0, 0, [group!(p, depth)])
        end
    end
    current(p) == '(' && throw(ArgumentError("Unknown call. Use * to multiply."))
    # The solver always works in horizontal and vertical coordinates.
    if p.coordinates != :plane
        name == "y" && throw(ArgumentError("Use x for the state, without y."))
        if p.coordinates == :time
            name == "t" && return Term(:x, 0, 0, Term[])
            name == "x" && return Term(:y, 0, 0, Term[])
        elseif name == "t"
            throw(ArgumentError("Use the time-dependent view for t."))
        end
    end
    name == "x" && return Term(:x, 0, 0, Term[])
    name == "y" && return Term(:y, 0, 0, Term[])
    name in ("pi", "π") && return Term(:literal, π, 0, Term[])
    name in RESERVED && throw(ArgumentError("Reserved name."))
    index = findfirst(==(name), p.names)
    if isnothing(index)
        push!(p.names, name)
        index = length(p.names)
    end
    return Term(:parameter, 0, index, Term[])
end

function binary_operator(c)
    c == '+' && return (:+, 1)
    c == '-' && return (:-, 1)
    c == '*' && return (:*, 2)
    c == '/' && return (:/, 2)
    c == '^' && return (:^, 3)
    return (:none, 0)
end

function primary!(p, depth)
    c = current(p)
    numeric = isdigit(c) || c == '.'
    if numeric
        left = number!(p)
    elseif c == '('
        left = group!(p, depth)
    elseif name_start(c)
        left = identifier!(p, depth)
    else
        throw(ArgumentError("Expected a number or name."))
    end
    # A name can immediately follow a number or closing parenthesis:
    # 2x, (x+1)y, sin(x)y. Only a number may multiply a group as in 2(x+y).
    if name_start(current(p)) || (numeric && current(p) == '(')
        return Term(:*, 0, 0, [left, expression!(p, 3, depth+1)])
    end
    return left
end

# Precedence climbing. A leading sign binds less tightly than a power.
# Numeric coefficients bind more tightly than division (1/2x == 1/(2*x)).
function expression!(p, minimum, depth)::Term
    depth <= 64 || throw(ArgumentError("Equation nested too deeply."))
    spaces!(p)
    c = current(p)
    if c == '+' || c == '-'
        advance!(p)
        arg = expression!(p, 3, depth+1)
        left = c == '-' ? Term(:-, 0, 0, [arg]) : arg
    else
        left = primary!(p, depth)
    end
    while true
        spaces!(p)
        c = current(p)
        tag, prec = binary_operator(c)
        prec < minimum && return left
        advance!(p)
        right = expression!(p, c == '^' ? prec : prec+1, depth+1)
        left = Term(tag, 0, 0, [left, right])
    end
end

function parse_equation(source, names, coordinates=:plane)
    0 < length(source) <= 256 || throw(ArgumentError("Use 1–256 characters per equation."))
    p = EquationParser(source, 1, names, coordinates)
    root = expression!(p, 1, 0)
    p.pos > ncodeunits(source) || throw(ArgumentError("Unexpected token. Use * to multiply."))
    return root
end
