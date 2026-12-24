# A vector target for the same 800 × 800 drawing used by Cairo. One logical
# pixel is half a TeX point. The negative y unit preserves screen coordinates.
struct TikzFigure
    io::IO
end

function tikz_color(color)
    c = color.argb
    return "{rgb,255:red,$((c >> 16) & 255);green,$((c >> 8) & 255);blue,$(c & 255)}"
end

tikz_num(x) = round(Float64(x); digits=3)
tikz_point(x, y) = "($(tikz_num(x)),$(tikz_num(y)))"
tikz_style(s::Stroke) = "draw=$(tikz_color(s.color)),line width=$(tikz_num(s.width/2))pt"
tikz_style(s::Fill) = "fill=$(tikz_color(s.color))"

function Strata.draw!(f::TikzFigure, r::Rect, s::Fill)
    println(f.io, "\\path[", tikz_style(s), "] ", tikz_point(r.x,r.y),
            " rectangle ", tikz_point(r.x+r.w,r.y+r.h), ";")
end

function Strata.draw!(f::TikzFigure, l::Line, s::Stroke)
    println(f.io, "\\path[", tikz_style(s), "] ", tikz_point(l.p0.x,l.p0.y),
            " -- ", tikz_point(l.p1.x,l.p1.y), ";")
end

function Strata.draw!(f::TikzFigure, t::Triangle, s::Fill)
    println(f.io, "\\path[", tikz_style(s), "] ", tikz_point(t.p0.x,t.p0.y),
            " -- ", tikz_point(t.p1.x,t.p1.y), " -- ", tikz_point(t.p2.x,t.p2.y), " -- cycle;")
end

function Strata.draw!(f::TikzFigure, c::Circle, s::Union{Fill,Stroke})
    println(f.io, "\\path[", tikz_style(s), "] ", tikz_point(c.cx,c.cy),
            " circle[radius=", tikz_num(c.radius/2), "pt];")
end

function Strata.set_clip!(f::TikzFigure, x, y, w, h)
    println(f.io, "\\end{scope}\n\\begin{scope}\n\\clip ", tikz_point(x,y),
            " rectangle ", tikz_point(x+w,y+h), ";")
end

const GREEK_TEX = Dict(zip("αβγδεζηθικλμνξπρςστυφχψωΓΔΘΛΞΠΣΥΦΨΩ",
    split("alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu nu xi pi rho varsigma sigma tau upsilon phi chi psi omega Gamma Delta Theta Lambda Xi Pi Sigma Upsilon Phi Psi Omega")))

const GREEK_LATIN = Dict(zip("οΑΒΕΖΗΙΚΜΝΟΡΤΧ", "oABEZHIKMNOPTX"))

# Parameter names are user input. Never emit TeX commands from a label.
function tikz_label(text)
    return join(map(collect(text)) do c
        c == '_' && return "\\_"
        haskey(GREEK_LATIN, c) && return string(GREEK_LATIN[c])
        haskey(GREEK_TEX, c) && return "\\ensuremath{\\$(GREEK_TEX[c])}"
        isascii(c) && (isletter(c) || isdigit(c) || c in " .-+=(),:") ? string(c) : "?"
    end)
end

function Strata.draw_sdf_text!(f::TikzFigure, atlas, x, y, label, size, color)
    ink = tikz_color(color)
    println(f.io, "\\node[anchor=base west,text=$ink,font=\\fontsize{$(size/2)}{$(size/2)}\\selectfont] at ",
            tikz_point(x,y+size), " {", tikz_label(label), "};")
end

function write_tikz(io, v)
    println(io, raw"""
    \documentclass[tikz,border=0pt]{standalone}
    \begin{document}
    \begin{tikzpicture}[x=0.5pt,y=-0.5pt,line cap=round,line join=round,inner sep=0pt]
    \clip (0,0) rectangle (800,800);
    \begin{scope}""")
    draw_figure!(TikzFigure(io), v)
    println(io, raw"""
    \end{scope}
    \end{tikzpicture}
    \end{document}""")
end
