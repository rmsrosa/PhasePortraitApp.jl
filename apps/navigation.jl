# Map the new unit square back into the previous one. Offsets are fractions
# of the old spans, measured from the lower left.
function viewbounds(bounds, kx, ky, dx, dy)
    0 < kx < Inf && 0 < ky < Inf || return nothing
    a, b, c, d = bounds
    width, height = b - a, d - c
    result = (a + dx * width, b + (dx + (kx - 1)) * width,
              c + dy * height, d + (dy + (ky - 1)) * height)
    return validbounds(result) ? result : nothing
end
