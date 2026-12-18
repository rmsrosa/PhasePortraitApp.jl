"""Exercise the static site under a project prefix, offline after initial load."""
import functools
import http.server
import os
import shutil
import statistics
import subprocess
import tempfile
import threading
from pathlib import Path

from playwright.sync_api import sync_playwright

root = Path(__file__).resolve().parent
with tempfile.TemporaryDirectory() as site, sync_playwright() as pw:
    prefix = "PhasePortraitApp.jl"
    shutil.copytree(root / "dist", Path(site) / prefix)
    handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=site)
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    browser = pw.chromium.launch(executable_path=os.getenv("CHROMIUM"))
    page = browser.new_page(viewport={"width": 1100, "height": 800})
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
    assert page.get_by_text("Experimental").is_visible()
    page.wait_for_function("document.querySelector('canvas').dataset.frame || "
                           "document.querySelector('#status').innerText.startsWith('Unable')")
    canvas = page.locator("canvas")
    state = "() => ({...document.querySelector('canvas').dataset})"
    print(browser.version, page.evaluate(state), flush=True)
    assert canvas.get_attribute("data-frame"), page.locator("#status").inner_text()
    server.shutdown()
    server.server_close()
    page.context.set_offline(True)

    def wait_frame(before):
        page.wait_for_function("n => Number(document.querySelector('canvas').dataset.frame) > n",
                               arg=int(before["frame"]))
        return page.evaluate(state)

    def read():
        return canvas.evaluate("c => Array.from(c.samples)")

    cases = []
    def record():
        vals = read()
        assert len(vals) == 2402, len(vals)
        cases.append((float(page.evaluate(state)["lambda"]), vals))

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
    page.wait_for_function("document.querySelector('canvas').samples[0] !== 2")
    record()
    assert image != canvas.screenshot()
    page.mouse.click(170, 157)
    page.wait_for_function("Number(document.querySelector('canvas').dataset.lambda) !== 1")
    record()
    solves = canvas.evaluate("c => c.measurements.filter(m => m.clockReads)")
    print("Frames including a solve", solves)
    assert len(solves) >= 3
    # The Strata scene has fixed logical dimensions. Exercise the radio
    # group, time slider, and clear button while the site is offline.
    page.mouse.click(34, 439)
    page.mouse.click(680, 420)
    page.wait_for_function("document.querySelector('canvas').dataset.orbits === '2'")
    page.mouse.click(96, 594)
    page.wait_for_function("document.querySelector('canvas').samples.length < 2402")
    assert len(read()) > 0
    page.mouse.click(150, 475)
    page.wait_for_function("document.querySelector('canvas').dataset.orbits === '0'")
    assert not read()
    # Inspect the drawing itself, away from the label in the side panel.
    def field_pixels():
        return canvas.evaluate("""c => {
            const data = c.getContext('2d').getImageData(500,100,460,620).data;
            let count = 0;
            for (let i = 0; i < data.length; i += 4)
                if (data[i] === 101 && data[i+1] === 134 && data[i+2] === 154) count++;
            return count;
        }""")

    assert field_pixels() > 0
    page.mouse.click(34, 309)
    page.wait_for_selector('canvas[data-idle="true"]')
    assert field_pixels() == 0
    assert not errors, errors
    browser.close()

# Native reference runs only after the offline browser and HTTP server have stopped.
requests = "".join(f"{v[0]} {v[1]} {lam} 24\n" for lam, v in cases)
reference = subprocess.run([os.getenv("JULIA", "julia"), "--project=" + str(root),
                            str(root / "reference.jl")], input=requests, text=True,
                           stdout=subprocess.PIPE, check=True)
for (lam, values), line in zip(cases, reference.stdout.splitlines(), strict=True):
    native = list(map(float, line.split()))
    error = max(abs(a-b) for a, b in zip(values, native, strict=True))
    print("λ", lam, "seed", values[:2], "max absolute error", error)
    assert error < 1e-8
