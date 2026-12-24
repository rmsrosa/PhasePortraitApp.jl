# Stream primitives only on request. The host retains the vector paths so that
# the export resolution is independent of the two on-screen canvases.
struct WebFigure end

function send_shape(kind, style, x, y, u, v, a=0f0, b=0f0)
    width = style isa Stroke ? style.width : 0f0
    ccall((:shape, "editor"), Cvoid,
          (Int32, Int32, Float32, Float32, Float32, Float32, Float32, Float32, Float32),
          Int32(kind), reinterpret(Int32, style.color.argb), width, x, y, u, v, a, b)
end

Strata.draw!(::WebFigure, r::Rect, s::Fill) = send_shape(1,s,r.x,r.y,r.w,r.h)
Strata.draw!(::WebFigure, l::Line, s::Stroke) =
    send_shape(2,s,l.p0.x,l.p0.y,l.p1.x,l.p1.y)
Strata.draw!(::WebFigure, c::Circle, s::Union{Fill,Stroke}) =
    send_shape(3,s,c.cx,c.cy,c.radius,0f0)
Strata.draw!(::WebFigure, t::Triangle, s::Fill) =
    send_shape(4,s,t.p0.x,t.p0.y,t.p1.x,t.p1.y,t.p2.x,t.p2.y)
Strata.set_clip!(::WebFigure, x,y,w,h) = send_shape(5,Fill(rgba(0,0,0)),x,y,w,h)

function Strata.draw_sdf_text!(::WebFigure, atlas, x, y, text, size, color)
    n = Int32(ncodeunits(text))
    reserve(n)
    for i in 1:n
        WasmTarget.linear_mem_store_u8!(Int32(i-1), codeunit(text,i))
    end
    ccall((:label, "editor"), Cvoid, (Int32, Int32, Float32, Float32, Float32),
          n, reinterpret(Int32, color.argb), x, y, size)
end

function publish_figure(v)
    v.export_format == 0 && return
    ccall((:figure, "editor"), Cvoid, (Int32, Int32), Int32(v.export_format), v.screen)
    v.export_format = 0
    draw_figure!(WebFigure(), v)
end
