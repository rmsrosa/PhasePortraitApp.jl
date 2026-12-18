using PhasePortraitApp
# Each request specifies an example, a seed, a duration and its parameter values.
for line in eachline(stdin)
    index, fields... = split(line)
    example = EXAMPLES[parse(Int, index)]
    x, y, t, values... = parse.(Float64, fields)
    system = with_parameters(PlanarSystem(example.rhs), values)
    p = Portrait(; system, seed=(x,y), final_time=t, field=false, nullclines=false)
    path = only(layers!(Cache(), p).orbit)
    println(join((v for point in path for v in point), ' '))
    flush(stdout)
end
