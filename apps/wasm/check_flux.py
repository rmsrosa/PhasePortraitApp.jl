"""Open Strata's freshly bundled Flux demo and exercise the WebGL2 renderer."""
import functools
import http.server
import threading
import os
import sys
from pathlib import Path

from playwright.sync_api import sync_playwright

path = Path(sys.argv[1]).resolve()
handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=path.parent)
with http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler) as server, sync_playwright() as pw:
    threading.Thread(target=server.serve_forever, daemon=True).start()
    browser = pw.chromium.launch(executable_path=os.getenv("CHROMIUM"),
                                 args=["--enable-unsafe-swiftshader"])
    page = browser.new_page(viewport={"width": 1320, "height": 820})
    page.on("pageerror", lambda err: print(err))
    page.on("console", lambda msg: print(msg.text) if msg.type == "error" else None)
    page.goto(f"http://127.0.0.1:{server.server_port}/{path.name}")
    page.wait_for_selector("canvas[data-version]", timeout=60000)
    page.mouse.click(645, 210)
    page.wait_for_selector('canvas[data-selected="5"]')
    print("Strata Flux passed", browser.version, page.locator("canvas").evaluate("c => ({...c.dataset})"))
    browser.close()
