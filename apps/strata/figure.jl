import Cairo
include("tikz.jl")

struct PrintFigure
    ctx::Cairo.CairoContext
end

function ink!(ctx, color)
    c = color.argb
    Cairo.set_source_rgb(ctx, ((c >> 16) & 0xff)/255, ((c >> 8) & 0xff)/255, (c & 0xff)/255)
end

function finish_path!(ctx, s::Stroke)
    ink!(ctx, s.color)
    Cairo.set_line_width(ctx, s.width)
    Cairo.stroke(ctx)
end

function finish_path!(ctx, s::Fill)
    ink!(ctx, s.color)
    Cairo.fill(ctx)
end

function Strata.draw!(f::PrintFigure, r::Rect, s::Fill)
    Cairo.rectangle(f.ctx, r.x, r.y, r.w, r.h)
    finish_path!(f.ctx, s)
end

function Strata.draw!(f::PrintFigure, l::Line, s::Stroke)
    Cairo.move_to(f.ctx, l.p0.x, l.p0.y)
    Cairo.line_to(f.ctx, l.p1.x, l.p1.y)
    finish_path!(f.ctx, s)
end

function Strata.draw!(f::PrintFigure, t::Triangle, s::Fill)
    Cairo.move_to(f.ctx, t.p0.x, t.p0.y)
    Cairo.line_to(f.ctx, t.p1.x, t.p1.y)
    Cairo.line_to(f.ctx, t.p2.x, t.p2.y)
    Cairo.close_path(f.ctx)
    finish_path!(f.ctx, s)
end

function Strata.draw!(f::PrintFigure, c::Circle, s::Union{Stroke,Fill})
    Cairo.arc(f.ctx, c.cx, c.cy, c.radius, 0., 2π)
    finish_path!(f.ctx, s)
end

function Strata.set_clip!(f::PrintFigure, x, y, w, h)
    Cairo.reset_clip(f.ctx)
    Cairo.rectangle(f.ctx, x,y,w,h)
    Cairo.clip(f.ctx)
end

function Strata.draw_sdf_text!(f::PrintFigure, atlas, x, y, label, size, color)
    ink!(f.ctx, color)
    Cairo.set_font_size(f.ctx, size)
    Cairo.move_to(f.ctx, x, y + size)
    Cairo.show_text(f.ctx, label)
    Cairo.new_path(f.ctx)
end

function save_figure(v, dir=pwd())
    format = v.export_format
    ext = ("svg", "png", "pdf", "tex")[format]
    stem = ("phase-portrait","bifurcation-diagram","phase-line","time-dependent")[v.screen]
    # Complete the drawing in a temporary file before publishing it. Never
    # replace a previous figure if a user clicks the same button twice.
    file, io = mktemp(dir)
    close(io)
    try
        if format == 4
            open(io -> write_tikz(io, v), file, "w")
        else
            surface = format == 1 ? Cairo.CairoSVGSurface(file, 800, 800) :
                      format == 2 ? Cairo.CairoRGBSurface(2400, 2400) :
                                    Cairo.CairoPDFSurface(file, 800, 800)
            try
                ctx = Cairo.CairoContext(surface)
                Cairo.set_line_cap(ctx, 1)
                format == 2 && Cairo.scale(ctx, 3, 3)
                draw_figure!(PrintFigure(ctx), v)
                if format == 2
                    iszero(Cairo.write_to_png(surface, file)) || error("PNG export failed")
                end
            finally
                Cairo.finish(surface)
            end
            iszero(Cairo.status(surface)) && filesize(file) > 0 || error("Figure export failed")
        end
        name = "$stem.$ext"
        index = 1
        while ispath(joinpath(dir, name))
            index += 1
            name = "$stem-$index.$ext"
        end
        mv(file, joinpath(dir, name))
        return name
    finally
        isfile(file) && rm(file)
    end
end

function export_requested!(v)
    v.export_format == 0 && return
    try
        v.export_message = "Saved " * save_figure(v)
    catch err
        v.export_message = "Export failed. Check the terminal."
        @warn "Cannot save figure" exception=(err, catch_backtrace())
    finally
        v.export_format = 0
    end
end
