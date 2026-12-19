# Map the new unit square back into the previous one. Offsets are fractions
# of the old spans, measured from the lower left. A uniform scale keeps the
# aspect ratio, including when the plot has margins for equal units.
function viewbounds(bounds, scale, dx, dy)
    isfinite(scale) && scale > 0 || return nothing
    a, b, c, d = bounds
    width, height = b - a, d - c
    result = (a + dx * width, b + (dx + (scale - 1)) * width,
              c + dy * height, d + (dy + (scale - 1)) * height)
    return validbounds(result) ? result : nothing
end
