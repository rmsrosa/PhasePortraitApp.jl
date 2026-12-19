using PhasePortraitApp
# Tabs preserve spaces in the two trailing equation fields.
for line in eachline(stdin)
    fields = split(line, '\t')
    index = parse(Int, fields[1])
    x, y, t, values... = parse.(Float64, fields[2:end-2])
    rhs = (String(fields[end-1]), String(fields[end]))
    @assert index == 0 || rhs == EXAMPLES[index].rhs
    system = with_parameters(PlanarSystem(rhs), values)
    p = Portrait(; system, seed=(x,y), final_time=t, field=false, nullclines=false)
    path = only(layers!(Cache(), p).orbit)
    println(join((v for point in path for v in point), ' '))
    flush(stdout)
end
