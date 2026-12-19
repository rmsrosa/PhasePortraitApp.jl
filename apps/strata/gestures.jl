# Strata exposes the wheel in InputState. Read simultaneous contacts from the
# same SDL2 instance, on the UI thread after Strata has pumped its events.
struct SDLFinger
    id::Int64
    x::Float32
    y::Float32
    pressure::Float32
end

struct Contacts
    device::Int64
    direct::Bool
    count::Int
    x::Float64
    y::Float64
    distance::Float64
end

function contacts(width, height)
    devices = Strata.@_sdl_ccall(:SDL_GetNumTouchDevices, Cint, ())
    for index in 0:devices-1
        id = Strata.@_sdl_ccall(:SDL_GetTouchDevice, Int64, (Cint,), index)
        n = Strata.@_sdl_ccall(:SDL_GetNumTouchFingers, Cint, (Int64,), id)
        n > 0 || continue
        kind = Strata.@_sdl_ccall(:SDL_GetTouchDeviceType, Cint, (Int64,), id)
        # SDL_TOUCH_DEVICE_DIRECT uses normalized window coordinates.
        # An indirect trackpad has its own coordinate system.
        direct = kind == 0
        !direct && n < 2 && continue
        p = Strata.@_sdl_ccall(:SDL_GetTouchFinger, Ptr{SDLFinger}, (Int64, Cint), id, 0)
        q = Strata.@_sdl_ccall(:SDL_GetTouchFinger, Ptr{SDLFinger}, (Int64, Cint), id, min(1, n-1))
        (p == C_NULL || q == C_NULL) && continue
        a, b = unsafe_load(p), unsafe_load(q)
        x = (a.x+b.x)*width/2
        y = (a.y+b.y)*height/2
        distance = direct ? hypot((a.x-b.x)*width, (a.y-b.y)*height) : hypot(a.x-b.x, a.y-b.y)
        return Contacts(id, direct, n, x, y, distance)
    end
    return nothing
end

Base.@kwdef mutable struct Navigation
    previous::Union{Nothing,Contacts} = nothing
    tap::Union{Nothing,Point} = nothing
    active::Bool = false
end

in_plot(box, x, y) = box.x <= x <= box.x+box.w && box.y <= y <= box.y+box.h

function navigate_input!(nav, v, box, input, fingers)
    old = nav.previous
    nav.previous = fingers
    x, y = Float64(input.mouse_x), Float64(input.mouse_y)
    if isnothing(fingers)
        if !isnothing(nav.tap)
            input.mouse_x, input.mouse_y = nav.tap
            input.mouse_clicked = true
        end
        nav.tap = nothing
        nav.active = false
        in_plot(box, x, y) || return
        wx, wy = input.wheel_x, input.wheel_y
        iszero(wx) && iszero(wy) && return
        if !iszero(input.key_mod & Strata.MOD_CTRL)
            k = exp(-0.12 * wy)
            navigate!(v, k, (1-k)*(x-box.x)/box.w, (1-k)*(1-(y-box.y)/box.h))
        else
            navigate!(v, 1.0, 36.0*wx/box.w, 36.0*wy/box.h)
        end
        return
    end
    f = fingers
    # Direct touches anchor at the midpoint. A trackpad anchors at the
    # pointer, and uses relative finger movement for translation.
    if f.direct
        x, y = f.x, f.y
    end
    if isnothing(old) || old.device != f.device
        nav.active = in_plot(box, x, y)
        nav.tap = nav.active && f.direct && f.count == 1 ? (x,y) : nothing
    end
    nav.active || return
    input.mouse_clicked = false
    if f.count != 1 || (!isnothing(nav.tap) && hypot(x-nav.tap[1], y-nav.tap[2]) > 8)
        nav.tap = nothing
    end
    if !isnothing(old) && old.device == f.device && old.count == f.count == 2 &&
       old.distance > 0 && f.distance > 0
        k = old.distance / f.distance
        dx = (old.x-f.x + (1-k)*(x-box.x))/box.w
        dy = (f.y-old.y + (1-k)*(box.y+box.h-y))/box.h
        (k == 1 && dx == dy == 0) || navigate!(v, k, dx, dy)
    end
end

function desktop_renderer(nav)
    function desktop!(list, v, ui, width, height, metrics)
        rect = widget_rect(ui, CANVAS)
        if rect.w > 100 && rect.h > 80 && ui.overlays.count == 0 && ui.input.window_focused
            navigate_input!(nav, v, viewport(rect, v), ui.input, contacts(width, height))
        else
            nav.previous = nav.tap = nothing
            nav.active = false
        end
        render!(list, v, ui, width, height, metrics)
    end
end
