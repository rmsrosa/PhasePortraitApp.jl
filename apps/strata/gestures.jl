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
    vx::Float64
    vy::Float64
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
        if a.id > b.id
            a, b = b, a
        end
        x = (a.x+b.x)*width/2
        y = (a.y+b.y)*height/2
        vx = (b.x-a.x) * (direct ? width : 1)
        vy = (b.y-a.y) * (direct ? height : 1)
        return Contacts(id, direct, n, x, y, vx, vy)
    end
    return nothing
end

# Match pinchScales in gestures.js. Measure the change in separation since
# the gesture began, cancelling any motion common to both fingers.
function pinch_scales(start, current, equal)
    dx, dy = abs(current.vx-start.vx), abs(current.vy-start.vy)
    k = hypot(start.vx, start.vy) / hypot(current.vx, current.vy)
    # Ignore small fluctuations in finger spacing during two-finger pans.
    abs(log(k)) < 0.01 && return (1.0, 1.0)
    # Preserve both pixels per unit and the plot rectangle throughout zoom.
    equal && return (k, k)
    ax, ay = atan(dx, dy), atan(dy, dx)
    return (k^(ax/max(ax, ay)), k^(ay/max(ax, ay)))
end

Base.@kwdef mutable struct Navigation
    previous::Union{Nothing,Contacts} = nothing
    start::Union{Nothing,Contacts} = nothing
    rect::Union{Nothing,Rect} = nothing
    scales::Point = (1.0, 1.0)
    tap::Union{Nothing,Point} = nothing
    active::Bool = false
end

in_plot(box, x, y) = box.x <= x <= box.x+box.w && box.y <= y <= box.y+box.h

function navigate_input!(nav, v, box, input, fingers)
    v.grab_only = false
    old = nav.previous
    x, y = Float64(input.mouse_x), Float64(input.mouse_y)
    ctrl = !iszero(input.key_mod & Strata.MOD_CTRL)
    if isnothing(fingers) || (!fingers.direct && ctrl)
        nav.previous = nothing
        nav.start = nothing
        if !isnothing(old) && old.direct && nav.active
            input.mouse_down = false
            v.drag.index = 0
        end
        if !isnothing(nav.tap)
            input.mouse_x, input.mouse_y = nav.tap
            input.mouse_clicked = true
        end
        nav.tap = nothing
        nav.active = false
        in_plot(box, x, y) || return
        wx, wy = input.wheel_x, input.wheel_y
        iszero(wx) && iszero(wy) && return
        if ctrl
            k = exp(-0.12 * (iszero(wy) ? wx : wy))
            shift = !iszero(input.key_mod & Strata.MOD_SHIFT)
            alt = !iszero(input.key_mod & Strata.MOD_ALT)
            kx = !equal_units(v) && alt && !shift ? 1.0 : k
            ky = !equal_units(v) && shift && !alt ? 1.0 : k
            navigate!(v, kx, ky, (1-kx)*(x-box.x)/box.w, (1-ky)*(1-(y-box.y)/box.h))
        else
            navigate!(v, 1.0, 1.0, 36.0*wx/box.w, 36.0*wy/box.h)
        end
        return
    end
    nav.previous = fingers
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
    if f.count != 1
        nav.tap = nothing
        v.drag.index = 0
    elseif f.direct
        # Reserve an existing curve on first contact. Defer empty-space taps
        # until release, so the first finger of a pinch cannot create a seed.
        v.grab_only = isnothing(old) || old.device != f.device
        if !isnothing(nav.tap) && hypot(x-nav.tap[1], y-nav.tap[2]) > 8
            nav.tap = nothing
        end
        input.mouse_x, input.mouse_y = isnothing(nav.tap) ? (x,y) : nav.tap
        input.mouse_down = true
    end
    if f.count != 2 || f.vx == f.vy == 0
        nav.start = nothing
    elseif isnothing(nav.start) || isnothing(old) || old.device != f.device
        nav.start = f
        nav.rect = box
        nav.scales = (1.0, 1.0)
    else
        r = nav.rect
        sx, sy = pinch_scales(nav.start, f, equal_units(v))
        kx, ky = sx/nav.scales[1], sy/nav.scales[2]
        nav.scales = (sx, sy)
        dx = (old.x-f.x + (1-kx)*(x-r.x))/r.w
        dy = (f.y-old.y + (1-ky)*(r.y+r.h-y))/r.h
        (kx == ky == 1 && dx == dy == 0) || navigate!(v, kx, ky, dx, dy)
    end
end

function open_url(url)
    status = Strata.@_sdl_ccall(:SDL_OpenURL, Cint, (Cstring,), url)
    iszero(status) || @warn "Could not open the repository in the default browser" url
end

function repository_button!(ui, launch=open_url)
    if ui_button!(ui, widget_id("repository"), "GitHub repository"; height=30f0, variant=VARIANT_SECONDARY)
        launch("https://github.com/rmsrosa/PhasePortraitApp.jl")
    end
end

function desktop_renderer(nav)
    panel!(ui, v) = controls!(ui, v; footer! = repository_button!)
    function desktop!(list, v, ui, width, height, metrics)
        rect = widget_rect(ui, CANVAS)
        if rect.w > 100 && rect.h > 80 && ui.overlays.count == 0 && ui.input.window_focused
            navigate_input!(nav, v, viewport(rect, v), ui.input, contacts(width, height))
        else
            nav.previous = nav.start = nav.tap = nothing
            nav.active = false
            v.drag.index = 0
        end
        render!(list, v, ui, width, height, metrics; panel!)
        export_requested!(v)
    end
end
