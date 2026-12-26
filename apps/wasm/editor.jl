# Strata owns the layout, scroll position, buttons and validation. Reserve
# the text rectangles for real browser inputs (selection, clipboard and IME).
function browser_input!(ui, id, buffer; width, height)
    ui_canvas!(ui, id; width, height, weight=0f0)
end

# The shared horizontal stack stretches its children to the plot height.
# A vertical stack lets the panel keep its own height inside the 12px padding.
function browser_controls!(ui, v, frame_height)
    begin_vstack!(ui; width=344f0)
    controls!(ui, v, browser_input!; height=frame_height - 24f0)
    end_container!(ui)
end

# Field slots 1–2 are equations, 3–6 are axis limits, 7 is final time,
# and each parameter adds two consecutive slots in discovery order.
function edit(b::Browser, slot::Int32, n::Int32)
    v = b.viewer
    0 <= n <= 1024 || return
    bytes = Vector{UInt8}(undef, n)
    for i in eachindex(bytes)
        bytes[i] = WasmTarget.linear_mem_load_u8(Int32(i-1))
    end
    buffer = TextBuffer(String(bytes))
    # Negative slots are exclusive to the scalar editor.
    if v.screen == 2
        ed = v.diagram
        if slot == -1
            ed.equation = buffer
            apply_scalar!(ed)
        elseif -5 <= slot <= -2
            ed.inputs[-slot-1] = buffer
        elseif 1 <= -slot-5 <= length(ed.fixed)
            ed.fixed[-slot-5] = buffer
        end
    elseif v.screen >= 3
        ed = scalar_editor(v)
        if slot == 1
            ed.equation = buffer
            edit_scalar!(ed, text_buffer_string(buffer))
        else
            edit_limits!(ed, slot, buffer)
        end
    elseif slot == 1 || slot == 2
        x, y = v.equations
        v.equations = slot == 1 ? (buffer, y) : (x, buffer)
        apply_equations!(v)
    else
        edit_limits!(v, slot, buffer)
    end
    return nothing
end

function edit_limits!(v, slot, buffer)
    if 3 <= slot <= 6
        v.inputs[slot-2] = buffer
    elseif slot == 7
        v.time_input = buffer
    elseif 8 <= slot <= 7 + length(v.ranges)
        v.ranges[slot-7] = buffer
    end
    return nothing
end

# The synchronous host callback copies the UTF-8 label and value before
# the next field or the framebuffer reuses the same linear memory.
function publish_field(ui, id, slot, label, buffer)
    r = widget_rect(ui, id)
    n = Int32(ncodeunits(label))
    reserve(n + buffer.len)
    for i in 1:n
        WasmTarget.linear_mem_store_u8!(Int32(i-1), codeunit(label, i))
    end
    WasmTarget.linear_mem_copy_u8!(n, buffer.bytes, buffer.len)
    ccall((:field, "editor"), Cvoid,
          (Int32, Float32, Float32, Float32, Float32, Int32, Int32),
          Int32(slot), r.x, r.y, r.w, r.h, n, buffer.len)
end

navigate(b::Browser, kx::Float64, ky::Float64, dx::Float64, dy::Float64) =
    navigate!(b.viewer, kx, ky, dx, dy)

function publish_fields(b, list_visible)
    ui, v = b.ui, b.viewer
    clip = widget_rect(ui, scroll_id(v))
    bounds = plot_bounds(v)
    overlays = list_visible ? Int32(1) : ui.overlays.count
    ccall((:panel, "editor"), Cvoid, (Float32, Float32, Int32, Float64, Float64, Float64, Float64, Float64),
          clip.y, clip.h, overlays, bounds[1], bounds[2], bounds[3], bounds[4], v.final_time)
    box = viewport(widget_rect(ui, CANVAS), v)
    ccall((:plot, "editor"), Cvoid, (Float32, Float32, Float32, Float32, Int32),
          box.x, box.y, box.w, box.h, Int32(equal_units(v)))
    list_visible && return nothing
    if v.screen == 2
        ed = v.diagram
        sweep = ed.model.sweep
        name = ed.model.settings[sweep].name
        publish_field(ui, widget_id("scalar_rhs"), -1, "Scalar derivative", ed.equation)
        for (i, label) in enumerate((name * " minimum", name * " maximum", "x minimum", "x maximum"))
            publish_field(ui, widget_id("diagram_limit$i"), -1-i, label, ed.inputs[i])
        end
        for (i, p) in enumerate(ed.model.settings)
            i == sweep && continue
            publish_field(ui, widget_id("fixed$i"), -5-i, "Fixed " * p.name, ed.fixed[i])
        end
        return nothing
    end
    if v.screen >= 3
        ed = scalar_editor(v)
        publish_field(ui, widget_id("ode_rhs"), 1, ed.timed ? "f(t,x)" : "f(x)", ed.equation)
        publish_limits(ui, ed, ed.timed ? ("t","x") : ("x","f(x)"))
        return nothing
    end
    publish_field(ui, RHS_IDS[1], 1, "x derivative", v.equations[1])
    publish_field(ui, RHS_IDS[2], 2, "y derivative", v.equations[2])
    publish_limits(ui, v, ("x","y"))
end

function publish_limits(ui, v, axes)
    for (i, p) in enumerate(v.settings)
        for j in 2i-1:2i
            label = p.name * (isodd(j) ? " minimum" : " maximum")
            publish_field(ui, widget_id("parameter_limit$j"), 7+j, label, v.ranges[j])
        end
    end
    for (i, label) in enumerate((axes[1]*" minimum", axes[1]*" maximum", axes[2]*" minimum", axes[2]*" maximum"))
        publish_field(ui, widget_id("limit$i"), 2+i, label, v.inputs[i])
    end
    if !(v isa ScalarEditor) || v.timed
        publish_field(ui, widget_id("final_time"), 7, v isa ScalarEditor ? "Duration" : "Final time", v.time_input)
    end
end
