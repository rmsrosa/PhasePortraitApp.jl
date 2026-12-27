"""Exercise the static site under a project prefix, offline after initial load."""
import functools
import http.server
import math
import os
import sys
import shutil
import statistics
import subprocess
import tempfile
import threading
import xml.etree.ElementTree as ET
from pathlib import Path

from playwright.sync_api import sync_playwright

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from gesture_smoke import check_gestures, drag_orbit, touch_orbit
from export_smoke import check_exports

root = Path(__file__).resolve().parent
with tempfile.TemporaryDirectory() as site, sync_playwright() as pw:
    prefix = "PhasePortraitApp.jl"
    shutil.copytree(root / "dist", Path(site) / prefix)
    handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=site)
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    browser = pw.chromium.launch(executable_path=os.getenv("CHROMIUM"))
    page = browser.new_page(viewport={"width": 1100, "height": 800}, has_touch=True)
    errors = []
    page.on("pageerror", lambda err: errors.append(str(err)))
    page.on("websocket", lambda ws: errors.append(ws.url))
    page.on("console", lambda msg: print(msg.text) if msg.type == "error" else None)
    base = f"http://127.0.0.1:{server.server_port}/{prefix}/"

    def check_request(request):
        if not request.url.startswith(base):
            errors.append(request.url)

    page.context.on("request", check_request)
    page.goto(base + "?test")
    repo = page.get_by_role("link", name="GitHub")
    assert repo.is_visible() and repo.get_attribute("href") == "https://github.com/rmsrosa/PhasePortraitApp.jl"
    assert repo.get_attribute("target") == "_blank"
    assert page.get_by_text("Experimental").is_visible()
    page.wait_for_function("document.querySelector('#portrait canvas').dataset.frame || "
                           "document.querySelector('#status').innerText.startsWith('Unable')")
    canvas = page.locator("#portrait canvas")
    sidebar = page.locator("#controls canvas")
    state = "() => ({...document.querySelector('#portrait canvas').dataset})"
    print(browser.version, page.evaluate(state), flush=True)
    assert canvas.get_attribute("data-frame"), page.locator("#status").inner_text()
    server.shutdown()
    server.server_close()
    page.context.set_offline(True)

    def wait_frame(before):
        page.wait_for_function("n => Number(document.querySelector('#portrait canvas').dataset.frame) > n",
                               arg=int(before["frame"]))
        return page.evaluate(state)

    def read():
        return canvas.evaluate("c => Array.from(c.samples)")

    def parameters():
        return canvas.evaluate("c => Array.from(c.parameters)")

    def idle():
        page.wait_for_selector('canvas[data-idle="true"]')

    def scroll(dy):
        sidebar.dispatch_event("wheel", {"clientX": 100, "clientY": 400, "deltaY": dy})
        idle()

    def field(name):
        return page.get_by_label(name, exact=True)

    def edit(name, value, key="Enter"):
        box = field(name)
        box.fill(value)
        if key:
            box.press(key)
        else:
            box.blur()
        idle()

    def step(name, up):
        box = field(name).bounding_box()
        page.mouse.click(box["x"] + box["width"] + 14, box["y"] + (9 if up else 27))
        idle()

    def choose_example(index):
        scroll(-2000)
        page.mouse.click(170, 114)
        page.wait_for_selector("#fields[hidden]", state="attached")
        # First row is Custom, followed by 44 px buttons with 4 px gaps.
        page.mouse.click(170, 162 + 48 * index)
        idle()

    def select_example(index, defaults):
        choose_example(index)
        page.wait_for_selector(f'canvas[data-example="{index}"][data-idle="true"]')
        assert parameters() == defaults, (index, parameters())

    cases = []

    def record(duration=24):
        values = read()
        assert all(map(math.isfinite, values))
        assert len(values) == 2 * (math.ceil(duration / 0.02) + 1), len(values)
        example = int(canvas.get_attribute("data-example"))
        rhs = [field(axis + " derivative").input_value() for axis in ("x", "y")]
        request = [example, *values[:2], duration, *parameters(), *rhs]
        cases.append((request, values))

    page.wait_for_selector('canvas[data-idle="true"]')
    record()
    image = canvas.screenshot()
    times = []
    for i in range(12):
        before = page.evaluate(state)
        page.mouse.move(600 + i*10, 400)
        times.append(float(wait_frame(before)["ms"]))
    print("Cached frame median (ms)", statistics.median(times))
    assert read() == cases[0][1]
    measurements = canvas.evaluate("c => c.measurements")
    assert measurements[0]["clockReads"] > 0, measurements
    assert all(m["clockReads"] == 0 for m in measurements[1:]), measurements
    page.mouse.click(810, 330)
    page.wait_for_function("document.querySelector('#portrait canvas').samples[0] !== 2")
    record()
    assert image != canvas.screenshot()
    page.mouse.click(170, 279)
    page.wait_for_function("document.querySelector('#portrait canvas').parameters[0] !== 1")
    record()
    solves = canvas.evaluate("c => c.measurements.filter(m => m.clockReads)")
    print("Frames including a solve", solves)
    assert len(solves) >= 3
    seed = read()[:2]
    select_example(2, [0.3])  # Damped pendulum
    record()
    assert read()[:2] == seed
    select_example(3, [1, 1, 0.3])  # Duffing oscillator
    record()
    # Change each Duffing parameter independently. Switching sliders must
    # leave the other values (including the Float64 default 0.3) intact.
    for i, x in enumerate((224, 184, 184)):
        before = parameters()
        page.mouse.click(x, 279 + 108.5*i)
        page.wait_for_selector('canvas[data-idle="true"]')
        after = parameters()
        assert [a != b for a, b in zip(after, before, strict=True)] == [j == i for j in range(3)]
        record()
    select_example(4, [1])  # Hopf normal form
    record()
    select_example(1, [1])  # Same parameter vector, different equations
    record()
    assert cases[-1][1] == cases[1][1]
    # A blank or malformed edit must not replace the last valid model.
    original = read()
    edit("x derivative", "sin(", "Tab")
    assert field("y derivative").evaluate("e => document.activeElement === e")
    assert read() == original
    edit("x derivative", "y")
    edit("y derivative", "-κ*x-b*y", None)
    assert parameters() == [1, 1]
    assert canvas.get_attribute("data-example") == "0"
    record()
    edit("κ minimum", "2")
    assert parameters() == [2, 1]
    edit("κ maximum", "1")
    assert parameters() == [2, 1]
    edit("κ maximum", "8")
    step("κ minimum", True)
    assert parameters() == [3, 1]
    edit("x derivative", "y-b*x", "Tab")
    assert parameters() == [1, 3]  # Reordered, preserving values by name.
    assert float(field("κ maximum").input_value()) == 8
    record()
    edit("y derivative", "sqrt(")
    assert read() == cases[-1][1]
    field("y derivative").fill("-κ*x")
    page.mouse.click(160, 229)  # Apply equations
    idle()
    record()

    select_example(1, [1])
    edit("x minimum", "-50")
    edit("y maximum", "1e2")
    step("x maximum", True)
    step("y minimum", False)
    bounds = [-50, 4, -5, 100]
    assert canvas.evaluate("c => c.bounds") == bounds
    for invalid in ("", "2e", "-50", "NaN", "Inf"):
        edit("x maximum", invalid)
        assert canvas.evaluate("c => c.bounds") == bounds
    edit("x maximum", "3")
    edit("x minimum", "-3")
    edit("y maximum", "4")
    edit("y minimum", "-4")
    assert read() == original

    # Shorten the exponentially growing saddle case to keep the same
    # absolute error criterion. Exercise the time stepper and invalid edits.
    scroll(1800)
    edit("Final time", "0.5")
    record(duration=0.5)
    step("Final time", True)
    record(duration=1.5)
    edit("Final time", "0")
    assert canvas.evaluate("c => c.duration") == 1.5
    edit("Final time", "1")
    select_example(5, [])
    record(duration=1)
    assert read()[:2] == seed
    # Linear saddle. The past is stored in physical time with the seed last.
    scroll(1800)
    direction_y = field("Final time").bounding_box()["y"] - 174
    page.mouse.click(170, direction_y)
    idle()
    past = read()
    assert past[-2:] == seed
    assert abs(past[0]-seed[0]/math.e) < 1e-6 and abs(past[1]-seed[1]*math.e) < 1e-6
    page.mouse.click(280, direction_y)
    idle()
    assert canvas.get_attribute("data-orbits") == "2" and read()[:2] == seed
    page.mouse.click(65, direction_y)
    idle()
    select_example(1, [1])
    record(duration=1)

    # Multiple starting points survive a system switch.
    page.mouse.click(34, 731)
    page.mouse.click(680, 420)
    page.wait_for_function("document.querySelector('#portrait canvas').dataset.orbits === '2'")
    select_example(3, [1, 1, 0.3])
    assert canvas.get_attribute("data-orbits") == "2"
    select_example(1, [1])
    page.mouse.click(150, 764)
    page.wait_for_function("document.querySelector('#portrait canvas').dataset.orbits === '0'")
    assert not read()
    # Inspect the drawing itself, away from the label in the side panel.
    def field_pixels():
        return canvas.evaluate("""c => {
            const data = c.getContext('2d').getImageData(140,100,460,620).data;
            let count = 0;
            for (let i = 0; i < data.length; i += 4)
                if (data[i] === 101 && data[i+1] === 134 && data[i+2] === 154) count++;
            return count;
        }""")

    assert field_pixels() > 0
    page.mouse.click(34, 609)
    page.wait_for_selector('canvas[data-idle="true"]')
    assert field_pixels() == 0

    # Rotate offline with an orbit and a pending equation edit. Each panel
    # has its own CSS scale, but the plot keeps its original Strata coordinates.
    def resize(width, height):
        page.set_viewport_size({"width": width, "height": height})
        page.wait_for_function("""() => {
            const c = document.querySelector('#controls canvas');
            const r = c.getBoundingClientRect();
            return Math.abs(c.height - r.height * c.width/r.width) < 1;
        }""")
        idle()
        plot, panel = canvas.bounding_box(), sidebar.bounding_box()
        for rect in (plot, panel):
            assert rect["x"] >= -1 and rect["y"] >= -1
            assert rect["x"] + rect["width"] <= width + 1
            assert rect["y"] + rect["height"] <= height + 1
        if height > width:
            assert plot["y"] + plot["height"] <= panel["y"] + 1
        else:
            assert panel["x"] + panel["width"] <= plot["x"] + 1
        return plot, panel

    plot, panel = resize(390, 844)
    assert plot["width"] > 370 and panel["width"] > 350
    page.touchscreen.tap(plot["x"] + 450 * plot["width"]/740, plot["y"] + 330 * plot["height"]/800)
    idle()
    assert all(abs(a-b) < 0.04 for a, b in zip(read()[:2], seed, strict=True))
    box = field("x derivative")
    rect = box.bounding_box()
    assert abs(rect["x"] - panel["x"] - 69 * panel["width"]/360) < 1
    assert abs(rect["y"] - panel["y"] - 141 * panel["width"]/360) < 1
    # Playwright's portable touchscreen API supports taps only. Chromium
    # also accepts a swipe starting over an HTML field above the canvas.
    def swipe_up(x, y, distance):
        session = page.context.new_cdp_session(page)
        for i in range(6):
            session.send("Input.dispatchTouchEvent", {
                "type": "touchStart" if i == 0 else "touchMove",
                "touchPoints": [{"x": x, "y": y - distance*i/5}],
            })
        session.send("Input.dispatchTouchEvent", {"type": "touchEnd", "touchPoints": []})
        session.detach()
        idle()

    if browser.browser_type.name == "chromium":
        swipe_up(rect["x"] + 15, rect["y"] + 15, 75)
        assert box.bounding_box()["y"] < rect["y"] - 40
        scroll(-2000)
        # A finger can land 14 CSS pixels beside the start. On a phone that
        # is more than 26 pixels in the underlying 740-pixel Strata canvas.
        x = plot["x"] + 450 * plot["width"]/740 - 14
        y = plot["y"] + 330 * plot["height"]/800
        swipe_up(x, y, 40)
        r = canvas.evaluate("c => c.plotRect")
        expected = (-3 + 6*(x-r["left"])/r["width"], 4 - 8*(y-40-r["top"])/r["height"])
        assert canvas.get_attribute("data-orbits") == "1"
        assert all(abs(a-b) < 0.04 for a, b in zip(read()[:2], expected, strict=True))
    mobile = read()
    box.fill("y+")
    resize(844, 390)
    assert box.input_value() == "y+" and read() == mobile
    box.fill("y")
    box.press("Enter")
    idle()
    resize(320, 568)
    scroll(2000)
    time_box = field("Final time").bounding_box()
    assert 0 < time_box["y"] < 568 - time_box["height"]
    edit("Final time", "0.5")
    assert canvas.evaluate("c => c.duration") == 0.5
    resize(1100, 800)
    assert canvas.evaluate("c => c.duration") == 0.5
    assert read()[:2] == mobile[:2]
    resize(390, 844)
    cached = read()
    before = canvas.evaluate("c => c.measurements.length")
    rect = canvas.evaluate("c => ({...c.plotRect, x:c.plotRect.left, y:c.plotRect.top})")

    def disable_equal():
        resize(1100, 800)
        scroll(-2000)
        page.mouse.click(34, 539)  # Equal x and y units
        idle()
        resize(390, 844)

    check_gestures(page, canvas, rect, "() => document.querySelector('#portrait canvas').bounds",
                   disable_equal)
    idle()
    assert read() == cached
    assert canvas.get_attribute("data-orbits") == "1"
    assert canvas.evaluate("(c,i) => c.measurements.slice(i).every(m => !m.clockReads)", before)

    # The scalar editor and diagram are independent of the portrait cache.
    resize(1100, 800)
    old_bounds = canvas.evaluate("c => c.bounds")
    page.mouse.click(140, 40)
    field("Scalar derivative").wait_for()
    idle()
    assert field("Scalar derivative").input_value() == "λ*x-x^3"
    assert canvas.evaluate("c => c.bounds") == [-2, 2, -2, 2]

    def branch_at(parameter, x, color):
        return canvas.evaluate("""(c, [p, x, color]) => {
            const [a,b,l,h] = c.bounds, r = c.plotRect
            const u = Math.round(r.left - c.getBoundingClientRect().left + r.width*(p-a)/(b-a))
            const v = Math.round(r.top - c.getBoundingClientRect().top + r.height*(h-x)/(h-l))
            const pixels = c.getContext('2d').getImageData(u-2,v-2,5,5).data
            for (let i=0; i<pixels.length; i+=4)
                if (color.every((value,j) => Math.abs(pixels[i+j] - value) < 3)) return true
            return false
        }""", [parameter, x, color])

    stable, unstable = [54,211,177], [255,139,110]
    assert branch_at(1, 1, stable) and branch_at(1, -1, stable)
    assert branch_at(1, 0, unstable) and branch_at(-1, 0, stable)
    assert branch_at(0, 0, [254,214,105])
    assert field_pixels() > 0
    page.mouse.click(34, 584)
    idle()
    assert field_pixels() == 0
    page.mouse.click(34, 584)
    idle()
    assert field_pixels() > 0
    rect = canvas.evaluate("c => c.plotRect")
    page.mouse.click(rect["left"] + rect["width"]/2, rect["top"] + rect["height"]/2)
    idle()
    assert not read()  # Inspect the pitchfork without adding an orbit.
    page.mouse.click(rect["left"] + rect["width"]*0.75, rect["top"] + rect["height"]*0.4375)
    idle()
    up = read()
    assert len(up) > 2 and all(abs(p-1) < 0.01 for p in up[::2])
    assert up[1] < up[-1] and abs(up[-1]-0.94) < 0.01
    assert branch_at(up[0], 0.5, [159,164,255])
    scroll(1800)
    page.mouse.click(170, 503)
    idle()
    assert abs(read()[1]-0.06) < 0.01 and read()[-2:] == up[:2]
    page.mouse.click(280, 503)
    idle()
    assert abs(read()[1]-0.06) < 0.01 and read()[-2:] == up[-2:]
    page.mouse.click(65, 503)
    idle()
    scroll(-2000)
    assert read() == up
    page.touchscreen.tap(rect["left"] + rect["width"]*0.25, rect["top"] + rect["height"]*0.125)
    idle()
    down = read()
    assert canvas.get_attribute("data-orbits") == "2"
    assert down[1] > down[-1] and abs(down[-1]-0.06) < 0.01
    assert branch_at(down[0], 1, [189,222,96])

    def check_motion():
        idle()
        assert branch_at(0.5, 0.4, [159,164,255]) and read() == down

    drag_orbit(page, rect["left"], rect["top"], rect["width"], rect["height"], check_motion)
    idle()
    assert canvas.get_attribute("data-orbits") == "2" and read() == down
    assert branch_at(1.25, 0.75, [159,164,255])
    scroll(2000)
    page.mouse.click(34, 624)  # Hold parameter
    idle()
    page.mouse.click(rect["left"] + rect["width"]*0.7, rect["top"] + rect["height"]*0.28)
    idle()
    assert read()[0] == down[0] and read()[1] != down[1]
    down = read()

    def start_dots():
        with page.expect_download() as svg:
            page.mouse.click(120, 758)
            idle()
        return ET.parse(svg.value.path()).findall(".//{*}circle[@r='5']")

    assert start_dots()
    page.mouse.click(34, 657)  # Show starting points
    idle()
    assert not start_dots() and read() == down
    page.mouse.click(34, 657)
    idle()
    scroll(-2000)
    page.mouse.click(34, 619)
    idle()
    assert not read()
    page.mouse.click(34, 619)
    idle()
    assert read() == down
    page.mouse.click(34, 648)
    idle()
    assert canvas.get_attribute("data-orbits") == "1" and read() == down
    page.mouse.click(145, 712)
    idle()
    assert not read()
    choose_example(2)
    assert field("Scalar derivative").input_value() == "λ-x^2"
    assert branch_at(1, -1, unstable)
    edit("Scalar derivative", "a*x-b")
    field("Fixed b").wait_for()
    page.mouse.click(165, 259)
    page.wait_for_selector("#fields[hidden]", state="attached")
    page.mouse.click(165, 329)
    idle()
    edit("Fixed a", "-2")
    edit("b minimum", "-5")
    assert canvas.evaluate("c => c.bounds") == [-5, 2, -2, 2]
    assert branch_at(1, -0.5, stable)
    edit("b minimum", "")
    edit("Scalar derivative", "y+b")
    assert canvas.evaluate("c => c.bounds") == [-5, 2, -2, 2]
    assert branch_at(1, -0.5, stable)
    edit("b minimum", "-5")
    edit("Scalar derivative", "a*x-b")
    resize(390, 844)
    assert field("Fixed a").input_value() == "-2"
    panel = sidebar.bounding_box()
    scale = panel["width"]/360
    page.touchscreen.tap(panel["x"] + 60*scale, panel["y"] + 40*scale)
    field("y derivative").wait_for()
    idle()
    assert canvas.evaluate("c => c.bounds") == old_bounds
    assert read() == cached
    # Inspect a saddle without replacing the current orbit.
    resize(1100, 800)
    select_example(6, [])
    for axis in ("x", "y"):
        edit(axis + " minimum", "-2")
        edit(axis + " maximum", "2")
    page.mouse.click(180, 77)  # Strogatz
    idle()
    ink = [31, 48, 53]
    assert branch_at(1, 0, ink) and branch_at(0, 0, ink)
    orbit = read()
    rect = canvas.evaluate("c => c.plotRect")
    page.touchscreen.tap(rect["left"] + rect["width"]/2, rect["top"] + rect["height"]/2)
    idle()
    assert read() == orbit
    # The cubic flow escapes before the final time in this corner.
    page.mouse.click(rect["left"] + rect["width"]*0.875, rect["top"] + rect["height"]*0.125)
    idle()
    assert len(read()) > 4 and read()[-1] > 2
    page.mouse.click(290, 77)  # Monochrome
    idle()
    assert branch_at(1, 0, [22, 22, 22])
    page.mouse.click(140, 40)
    field("Scalar derivative").wait_for()
    idle()
    choose_example(5)
    assert field("Scalar derivative").input_value() == "λ*x+x^3-x^5"
    assert branch_at(1, 1.272, [22, 22, 22])
    # Just above the solid branch, only the filled slice marker has ink.
    assert not branch_at(0, 1.03, [22, 22, 22])
    page.mouse.click(34, 500)  # Parameter slice at zero
    idle()
    assert branch_at(0, 1.03, [22, 22, 22])
    choose_example(7)
    assert field("Scalar derivative").input_value() == "ρ*(a+x^2/(1+x^2))-x"
    assert field("Fixed a").input_value() == "0.05"
    edit("Fixed a", "0.5")
    assert field("Fixed a").input_value() == "0.5"
    assert canvas.evaluate("c => c.bounds") == [0, 3, 0, 3]
    scroll(2000)

    def export_click(fmt):
        page.mouse.click({"SVG": 120, "PNG": 179, "PDF": 238, "TikZ": 297}[fmt], 758)
        idle()

    check_exports(page, export_click, "bifurcation-diagram")
    choose_example(8)
    assert field("Scalar derivative").input_value() == "λ*x^3-x"
    assert canvas.evaluate("c => c.bounds") == [-2, 2, -6, 6]
    # Manifold layers remain independent of the orbit controls.
    page.mouse.click(60, 40)
    field("x derivative").wait_for()
    idle()
    page.mouse.click(65, 77)  # Classic
    idle()
    select_example(5, [])
    scroll(1800)
    time_y = field("Final time").bounding_box()["y"]
    before = read()
    page.mouse.click(34, time_y - 81)
    idle()
    assert branch_at(0, 1, [104, 196, 255]) and branch_at(0, -1, [104, 196, 255])
    page.mouse.click(34, time_y - 48)
    idle()
    assert any(branch_at(x, 0, [255, 151, 100]) for x in (0.8, 0.85, 0.9, 0.95))
    assert read() == before
    page.mouse.click(34, time_y - 81)
    idle()
    assert not branch_at(0, 1, [104, 196, 255])
    # On a short phone the final row in each list starts below the panel.
    # Swiping over buttons must scroll only the list, without selecting a row.
    page.mouse.click(140, 40)
    idle()
    choose_example(1)
    _, panel = resize(320, 568)
    scale = panel["width"]/360
    height = sidebar.evaluate("c => c.height")
    center = panel["x"] + 170*scale

    def tap_panel(y):
        page.touchscreen.tap(center, panel["y"] + y*scale)
        idle()

    for label in ("Scalar derivative", "x derivative"):
        scroll(-2000)
        original = field(label).bounding_box()["y"]
        tap_panel(114)
        assert page.locator("#fields").is_hidden()
        if browser.browser_type.name == "chromium":
            for _ in range(3):
                swipe_up(center, panel["y"] + 282*scale, 138*scale)
        else:
            scroll(2000)
        assert page.locator("#fields").is_hidden()
        tap_panel(height - 48)
        assert abs(field(label).bounding_box()["y"] - original) < 1
        if label == "Scalar derivative":
            assert field(label).input_value() == "λ*x^3-x"
            page.touchscreen.tap(panel["x"] + 60*scale, panel["y"] + 40*scale)
            idle()
        else:
            assert canvas.get_attribute("data-example") == "7"
    tap_panel(114)
    tap_panel(114)  # Back to controls
    assert field("x derivative").is_visible() and canvas.get_attribute("data-example") == "7"
    assert parameters() == [2, 1, 0.5, 2, 0.5, 1]
    assert field("x derivative").input_value() == "(λ-a*x-b*y)*x"
    # Inspect the rendered triangles, including tips coincident with samples.
    resize(1100, 800)
    page.mouse.click(140, 40)
    idle()
    choose_example(1)
    page.mouse.click(180, 77)  # Strogatz
    idle()
    rect = canvas.evaluate("c => c.plotRect")
    page.mouse.click(rect["left"] + 0.0875*rect["width"], rect["top"] + 0.9275*rect["height"])
    idle()
    orbit = read()
    scroll(2000)

    def arrow_tips():
        with page.expect_download() as svg:
            export_click("SVG")
        figure = ET.parse(svg.value.path())
        return [float(node.get("points").split()[1]) for node in figure.findall(".//{*}polygon")
                if node.get("fill") == "#157b71"]

    tips = arrow_tips()
    assert len(tips) == 3 and tips[0] > tips[1] > tips[2], tips
    assert abs(tips[0] - 2*tips[1] + tips[2]) < 0.01
    page.mouse.click(280, 631)  # End only
    idle()
    end = arrow_tips()
    assert len(end) == 1 and abs(end[0] - (2*tips[2] - tips[1])) < 0.01, end
    assert read() == orbit

    # A cubic has four complete regular orbits. Clicks must not create seeds.
    page.mouse.click(220, 40)
    idle()
    assert field("f(x)").input_value() == "a*x-x^3"
    assert canvas.get_attribute("data-orbits") == "4"
    left, y0, right, y1 = read()
    assert 1 < right < left < 2 and y0 == y1 == 0
    # Visibility is a drawing option. The exported phase line keeps its orbits.
    def phase_svg():
        with page.expect_download() as svg:
            page.mouse.click(120, 607)
            idle()
        return svg.value.path().read_text()

    assert 'stroke="#422b91"' in phase_svg()
    page.mouse.click(44, 462)  # Show graph y = f(x)
    idle()
    hidden = phase_svg()
    assert 'stroke="#422b91"' not in hidden and hidden.count("<polygon ") == 4
    assert read() == [left, y0, right, y1]
    page.mouse.click(44, 462)
    idle()
    edit("f(x)", "(x-0.125)^2")
    assert canvas.get_attribute("data-orbits") == "2"
    tangent = read()
    edit("f(x)", "t+x")
    assert read() == tangent
    choose_example(1)
    assert canvas.get_attribute("data-orbits") == "4"
    page.mouse.click(300, 40)
    idle()
    assert field("f(t,x)").input_value() == "sin(t)-a*x"
    assert parameters() == [1]
    edit("f(t,x)", "t-x")
    rect = canvas.evaluate("c => c.plotRect")
    if browser.browser_type.name == "chromium":
        touch_orbit(page, rect["left"], rect["top"], rect["width"], rect["height"])
        idle()
        assert canvas.get_attribute("data-orbits") == "2"
        assert abs(read()[0]-1) < 0.04 and abs(read()[1]+1) < 0.04
    page.mouse.click(rect["left"] + 0.25*rect["width"], rect["top"] + 0.25*rect["height"])
    idle()
    assert canvas.get_attribute("data-orbits") == "4"
    sample = read()
    assert abs(sample[0]+3) < 0.03 and abs(sample[1]-1.5) < 0.03
    assert sample[-2] > sample[0]
    assert abs(sample[-1] - (sample[-2]-1+(sample[1]-sample[0]+1)*math.exp(-12))) < 1e-5
    scroll(2000)
    check_exports(page, export_click, "time-dependent")
    page.mouse.click(220, 40)
    idle()
    assert field("f(x)").input_value() == "a*x-x^3"
    assert not errors, errors
    browser.close()

# Native reference runs only after the offline browser and HTTP server have stopped.
requests = "".join("\t".join(map(str, request)) + "\n" for request, _ in cases)
reference = subprocess.run([os.getenv("JULIA", "julia"), "--project=" + str(root),
                            str(root / "reference.jl")], input=requests, text=True,
                           stdout=subprocess.PIPE, check=True)
for (request, values), line in zip(cases, reference.stdout.splitlines(), strict=True):
    native = list(map(float, line.split()))
    error = max(abs(a-b) for a, b in zip(values, native, strict=True))
    print("Example, seed, duration, parameters", request, "max absolute error", error)
    assert error < 1e-8
