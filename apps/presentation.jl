# Shared display conventions. The numerical engine never depends on the style.
const TIME_DIRECTIONS = ["Forward", "Backward", "Both"]
const PLOT_STYLES = ["Classic", "Strogatz", "Monochrome"]
const STROGATZ = (paper=(251,250,247), ink=(31,48,53), curve=(21,123,113),
                  accent=(201,81,37), field=(158,179,178), dx=(116,92,153), dy=(183,115,52))
const MONOCHROME = (paper=(255,255,255), ink=(22,22,22), curve=(22,22,22),
                    accent=(22,22,22), field=(181,181,181), dx=(90,90,90), dy=(127,127,127))
plot_colors(style) = style == 3 ? MONOCHROME : STROGATZ

function marker_kind(kind)
    kind in (:stable_node, :stable_focus, :sink) && return :stable
    kind in (:unstable_node, :unstable_focus, :source) && return :unstable
    kind == :saddle && return :saddle
    return :uncertain
end

function stability_label(kind)
    kind == :stable_node && return "Stable node"
    kind == :unstable_node && return "Unstable node"
    kind == :stable_focus && return "Stable focus"
    kind == :unstable_focus && return "Unstable focus"
    kind == :saddle && return "Saddle"
    kind == :sink && return "Sink"
    kind == :source && return "Source"
    kind == :nonhyperbolic && return "Nonhyperbolic / unresolved"
    return "Inconclusive"
end

function spectrum_label(eq)
    a,b = eq.eigenvalues
    eq.kind == :inconclusive && return "Jacobian unresolved"
    u = string(round(real(a); sigdigits=4))
    if iszero(imag(a))
        return "Eigenvalues: " * u * ", " * string(round(real(b); sigdigits=4))
    end
    return "Eigenvalues: " * u * " +/- " * string(round(imag(a); sigdigits=4)) * "i"
end

# Use a dimensionless slider so a narrow interval far from zero does not
# collapse when converted to Float32 for a native slider.
function slice_position(model, fraction)
    a,b,_,_ = diagram_bounds(model)
    fraction == 1 && return b
    return clamp(a + Float64(fraction)*(b-a),a,b)
end

# Use line style as well as hue to distinguish the two invariant manifolds.
function manifold_colors(style, dark)
    style == 3 && return ((22,22,22), (22,22,22))
    return dark ? ((104,196,255), (255,151,100)) : ((35,94,178), (181,61,40))
end

function manifold_message(m)
    m.incomplete && return "Some branches could not be traced."
    isempty(m.stable) && isempty(m.unstable) && return "No saddles in view."
    return ""
end

critical_code(k) = k == :fold ? "SN" : k == :transcritical ? "TC" : "PF"
function critical_label(e)
    kind = e.kind == :fold ? "Saddle-node" :
           e.kind == :transcritical ? "Transcritical" :
           e.kind == :supercritical ? "Supercritical pitchfork" : "Subcritical pitchfork"
    return kind * "  " * string(round.(e.point; sigdigits=6))
end

semistable(e) = e.kind == :fold || e.kind == :transcritical
