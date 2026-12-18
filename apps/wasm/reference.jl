using PhasePortraitApp
# Emit plain text for browser tests, using the unmodified native solver and tolerances.
for line in eachline(stdin)
    x, y, λ, t = parse.(Float64, split(line))
    p = Portrait(; λ, seed=(x,y), final_time=t, field=false, nullclines=false)
    path = only(layers!(Cache(), p).orbit)
    println(join((v for point in path for v in point), ' '))
    flush(stdout)
end
