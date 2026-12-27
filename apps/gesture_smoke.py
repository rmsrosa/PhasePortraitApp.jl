"""Exercise the same gestures on a Plotly drag rectangle and a Strata viewport."""
import math


def check_gestures(page, target, rect, bounds_js, disable_equal):
    left, top, width, height = [rect[key] for key in ("x", "y", "width", "height")]
    x, y = round(left + width * 0.4), round(top + height * 0.4)
    u, v = (x-left)/width, 1 - (y-top)/height

    def expect(bounds):
        # Check the effective viewport as well as all four editable limits.
        page.wait_for_function("""expected => {
            const limits = ['x minimum','x maximum','y minimum','y maximum'].map(
                label => Number(document.querySelector('input[aria-label="' + label + '"]').value))
            const actual = (""" + bounds_js + """)()
            return [limits, actual].every(values => expected.every(
                (n,i) => Math.abs(n-values[i]) < 0.0001))
        }""", arg=bounds, timeout=15000)

    def wheel(dx, dy, ctrl=False, **keys):
        target.dispatch_event("wheel", {"clientX": x, "clientY": y,
                                        "deltaX": dx, "deltaY": dy, "ctrlKey": ctrl, **keys})

    expect([-3, 3, -4, 4])
    # A burst must accumulate even when the previous render is still pending.
    for _ in range(4):
        wheel(0, -25*math.log(2), True)
    a, c = -3+3*u, -4+4*v
    expect([a, a+3, c, c+4])
    wheel(width/8, height/8)
    expect([a+3/8, a+3+3/8, c-0.5, c+3.5])
    wheel(-width/8, -height/8)
    wheel(0, 100*math.log(2), True)
    expect([-3, 3, -4, 4])

    # Replay Safari's cumulative GestureEvent scales independently of
    # hardware support in the test runner.
    target.evaluate("""(el, [clientX,clientY]) => {
        function gesture(type, scale) {
            const e = new Event(type, {bubbles:true, cancelable:true})
            el.dispatchEvent(Object.assign(e, {clientX, clientY, scale}))
        }
        gesture('gesturestart', 1)
        gesture('gesturechange', 1.5)
        gesture('gesturechange', 2)
        gesture('gestureend', 2)
    }""", [x, y])
    expect([a, a+3, c, c+4])
    wheel(0, 100*math.log(2), True)
    expect([-3, 3, -4, 4])

    # Gestures must keep the plot rectangle stable in either mode.
    equal = True
    bounds = [-3, 3, -4, 4]

    def anchor():
        nonlocal x, y, width, height, u, v
        left, top, width, height = target.evaluate("""el => {
            const r = el.plotRect || el.getBoundingClientRect()
            return [r.left, r.top, r.width, r.height]
        }""")
        x, y = round(left + width*0.4), round(top + height*0.4)
        u, v = (x-left)/width, 1 - (y-top)/height

    def changed(kx, ky, dx=0, dy=0):
        a, b, c, d = bounds
        w, h = b-a, d-c
        a += w*(u - kx*(u + dx/width))
        c += h*(v - ky*(v - dy/height))
        bounds[:] = [a, a + w*kx, c, c + h*ky]
        expect(bounds)

        width_px, height_px = target.evaluate("""el => {
            const r = el.plotRect || el.getBoundingClientRect()
            return [r.width, r.height]
        }""")
        assert abs(width_px-width) < 1 and abs(height_px-height) < 1
        if equal:
            assert math.isclose(width_px/(w*kx), height_px/(h*ky), rel_tol=0.01)

    wheel(-300*math.log(2), 0, altKey=True)
    changed(0.5, 0.5)
    wheel(0, 100*math.log(2), True, shiftKey=True)
    changed(2, 2)

    session = None
    if page.context.browser.browser_type.name == "chromium":
        session = page.context.new_cdp_session(page)

        def touch(event, points):
            session.send("Input.dispatchTouchEvent", {"type": event, "touchPoints": [
                {"x": x+dx, "y": y+dy, "id": i} for i, (dx, dy) in enumerate(points)]})

        def pinch(vx, vy, scale, dx=0, dy=0):
            anchor()
            touch("touchStart", [(-vx, -vy)])
            touch("touchStart", [(-vx, -vy), (vx, vy)])
            touch("touchMove", [(dx-scale*vx, dy-scale*vy), (dx+scale*vx, dy+scale*vy)])
            touch("touchEnd", [])

        pinch(28, 0, 2)
        changed(0.5, 0.5)
        pinch(0, 56, 0.5)
        changed(2, 2)

    disable_equal()
    equal = False
    anchor()
    if session:
        pinch(28, 0, 1, 18, -16)
        changed(1, 1, 18, -16)
        pinch(28, 0, 2)
        changed(0.5, 1)
        pinch(0, 28, 2)
        changed(1, 0.5)
        pinch(20, -20, 2, 12, 14)
        changed(0.5, 0.5, 12, 14)
        pinch(40, 20, 0.5)
        changed(2, 2 ** (math.atan2(1, 2) / math.atan2(2, 1)))
        session.detach()

    # Trackpads that expose only a scalar magnification can use modifiers.
    anchor()
    wheel(0, -100*math.log(2), True, shiftKey=True)
    changed(0.5, 1)
    anchor()
    wheel(0, 100*math.log(2), True, altKey=True)
    changed(1, 2)

    # macOS trackpads report both components of Option + scroll. A pinch
    # can arrive with just a scalar, even when a separate key is held.
    unit = 300*math.log(2)
    wheel(-unit, 0, altKey=True)
    changed(0.5, 1)
    wheel(0, unit, altKey=True)
    changed(1, 0.5)
    wheel(unit, -unit/2, altKey=True)
    changed(2, math.sqrt(2))
    page.keyboard.down("x")
    wheel(0, 100*math.log(2), True)
    page.keyboard.up("x")
    changed(2, 1)
    page.keyboard.down("y")
    target.evaluate("""(el, [clientX,clientY]) => {
        for (const [name,scale] of [['gesturestart',1], ['gesturechange',2], ['gestureend',2]])
            el.dispatchEvent(Object.assign(new Event(name, {bubbles:true, cancelable:true}),
                                           {clientX, clientY, scale}))
    }""", [x, y])
    page.keyboard.up("y")
    changed(1, 0.5)
    wheel(0, 100*math.log(2), True)
    changed(2, 2)


def drag_orbit(page, left, top, width, height, check_motion):
    """Grab the interior of the first pitchfork orbit, offset by four pixels."""
    start = (left + 0.75*width + 4, top + 0.34*height)
    page.mouse.click(*start)
    page.mouse.move(*start)
    page.mouse.down()
    page.mouse.move(left + 0.625*width, top + 0.4375*height, steps=5)
    check_motion()
    page.mouse.move(left + 0.8125*width, top + 0.375*height, steps=4)
    page.mouse.up()
    page.mouse.move(left + width/2, top + height/2)


def touch_orbit(page, left, top, width, height):
    """Drag the backward half of x(t) = t-1+exp(-t) by touch."""
    session = page.context.new_cdp_session(page)

    def touch(event, t, x, offset=0):
        points = [{"x": left + width*(6+t)/12 + offset, "y": top + height*(3-x)/6, "id": 0}]
        session.send("Input.dispatchTouchEvent", {"type": event, "touchPoints": points})

    touch("touchStart", -1, math.e-2, offset=-12)
    touch("touchMove", 1, -1)
    session.send("Input.dispatchTouchEvent", {"type": "touchEnd", "touchPoints": []})
    session.detach()
