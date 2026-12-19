"""Exercise the same gestures on a Plotly drag rectangle and a Strata viewport."""
import math


def check_gestures(page, target, rect, bounds_js):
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

    # Equal units changes the plot rectangle when just one interval changes.
    # Read the current rectangle before the next gesture.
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
        # The two scales must still agree, up to CSS pixel rounding.
        width_px, height_px = target.evaluate("""el => {
            const r = el.plotRect || el.getBoundingClientRect()
            return [r.width, r.height]
        }""")
        assert math.isclose(width_px/(w*kx), height_px/(h*ky), rel_tol=0.01)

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
