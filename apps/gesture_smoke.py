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

    def wheel(dx, dy, ctrl=False):
        target.dispatch_event("wheel", {"clientX": x, "clientY": y,
                                        "deltaX": dx, "deltaY": dy, "ctrlKey": ctrl})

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

    if page.context.browser.browser_type.name == "chromium":
        session = page.context.new_cdp_session(page)

        def touch(event, points):
            session.send("Input.dispatchTouchEvent", {"type": event, "touchPoints": [
                {"x": x+dx, "y": y+dy, "id": i} for i, (dx, dy) in enumerate(points)]})

        # Add the second contact after the first, double the distance and
        # translate the midpoint 12 pixels right and 14 down.
        touch("touchStart", [(-28, 0)])
        touch("touchStart", [(-28, 0), (28, 0)])
        touch("touchMove", [(-44, 14), (68, 14)])
        touch("touchEnd", [])
        session.detach()
        a -= 3*12/width
        c += 4*14/height
        expect([a, a+3, c, c+4])
