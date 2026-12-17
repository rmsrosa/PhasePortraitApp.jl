using Test, PhasePortraitApp

@testset "Van der Pol" begin
    @test velocity(2, 1, 2) == (1,-8)
    cache = Cache()
    p = Portrait(λ=0., seed=(1.,0.))
    s = layers!(cache, p)
    @test length(only(s.orbit)) == 1201
    @test all(hypot(x-cos(t), y+sin(t)) < 1e-5
              for ((x,y),t) in zip(only(s.orbit), 0:0.02:24))
    @test length(s.field) == 360
    @test all(hypot((line[2] .- line[1])...) ≈ 0.2 for line in s.field)
    @test all(abs(y)<1e-12 for (x,y) in only(s.dx))
    @test all(abs(x)<1e-12 for (x,y) in only(s.dy))
    q = layers!(cache, Portrait())
    @test q.field !== s.field && q.orbit !== s.orbit
    @test length(q.dy) == 3
    @test all(abs(velocity(x,y,1)[2]) < 0.002 for line in q.dy for (x,y) in line)
    r = layers!(cache, Portrait(seed=(0.,0.)))
    @test r.field === q.field && r.dy === q.dy
    @test all(==((0.,0.)), only(r.orbit))
    z = layers!(cache, Portrait(seed=(0.,0.), bounds=(-1.,1.,-3.,2.)))
    @test z.orbit === r.orbit && z.field !== r.field
    @test all(isempty, layers!(cache, Portrait(field=false, trajectory=false, nullclines=false)))
    @test_throws ArgumentError layers!(cache, Portrait(bounds=(1.,0.,1.,2.)))
end

@testset "Layer dependencies" begin
    cache = Cache()
    @test isempty(layers!(cache, Portrait(trajectory=false)).orbit)
    @test isnothing(cache.orbit.key)
    first_view = layers!(cache, Portrait())
    hidden = layers!(cache, Portrait(field=false, equal=false))
    @test isempty(hidden.field)
    @test hidden.orbit === first_view.orbit
    restored = layers!(cache, Portrait(nullclines=false))
    @test isempty(restored.dx) && isempty(restored.dy)
    @test restored.field === first_view.field
    for arrow in first_view.field
        x, y = (arrow[1] .+ arrow[2]) ./ 2
        u, v = velocity(x,y,1)
        dx, dy = arrow[2] .- arrow[1]
        @test u*dx + v*dy > 0 && abs(u*dy - v*dx) < 1e-12
    end
end
