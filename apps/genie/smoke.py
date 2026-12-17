"""Run against a local Genie server with Playwright and Chromium installed."""
import os

from playwright.sync_api import sync_playwright


with sync_playwright() as playwright:
    browser = playwright.chromium.launch(executable_path=os.getenv("CHROMIUM"))
    page = browser.new_page()
    page.set_default_timeout(120_000)
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    page.goto("http://127.0.0.1:" + os.getenv("PORT", "3000"))

    def check(condition):
        page.wait_for_function(
            "() => { const g = document.querySelector('.js-plotly-plot');"
            f"return g?.data?.length && ({condition}) }}"
        )

    check("g.data.length === 5 && g.layout.yaxis.scaleanchor === 'x'")
    page.locator(".nsewdrag").click(position={"x": 100, "y": 180})
    check("g.data[4].x[0] !== 2 && g.data[4].x[0] === g.data[3].x[0]")
    page.locator("#field").uncheck()
    check("g.data[0].x.length === 0")
    page.locator("#lambda").fill("0")
    check("g.data[2].x.every(x => Math.abs(x) < 1e-8)")
    page.locator("#equal").uncheck()
    page.locator("#xmin").fill("-5")
    page.locator("#xmin").press("Tab")
    check("g.layout.xaxis.range[0] === -5 && !g.layout.yaxis.scaleanchor")
    page.locator("#trajectory").uncheck()
    page.locator("#nullclines").uncheck()
    check("g.data.every(trace => trace.x.length === 0)")
    assert not errors, errors
    browser.close()
    print("Web interactions passed")
