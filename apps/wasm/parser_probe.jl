# Feasibility only. No public input. Exercise precedence and the existing Term
# representation without invoking the Julia frontend, symbol interning or PCRE.
function polynomial(text, pos, min_prec)::Tuple{P.Term,Int}
    c = text[pos]
    pos += 1
    if c == '('
        left, pos = polynomial(text, pos, 0)
        text[pos] == ')' || throw(ArgumentError("Expected )"))
        pos += 1
    elseif c == 'x' || c == 'y'
        left = P.Term(c == 'x' ? :x : :y, 0., 0, P.Term[])
    elseif '0' <= c <= '9'
        left = P.Term(:literal, Float64(c - '0'), 0, P.Term[])
    else
        throw(ArgumentError("Expected variable or digit"))
    end
    while pos <= length(text)
        op = text[pos]
        prec = op == '^' ? 3 : op == '*' ? 2 : op == '+' || op == '-' ? 1 : -1
        prec < min_prec && break
        right, pos = polynomial(text, pos+1, op == '^' ? prec : prec+1)
        tag = op == '^' ? :^ : op == '*' ? :* : op == '+' ? :+ : :-
        left = P.Term(tag, 0., 0, P.Term[left, right])
    end
    return left, pos
end

function arithmetic(x, y, λ)
    text = λ == 1 ? "(1-x^2)*y-x" : "x+y*2"
    node, pos = polynomial(text, 1, 0)
    pos == length(text)+1 || throw(ArgumentError("Unexpected token"))
    return P.evaluate(node, x, y, Float64[])
end
