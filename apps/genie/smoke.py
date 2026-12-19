"""Run against a local Genie server with Playwright and Chromium installed."""
import os
import sys
from pathlib import Path

from playwright.sync_api import sync_playwright

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from gesture_smoke import check_gestures


with sync_playwright() as playwright:
    browser = playwright.chromium.launch(executable_path=os.getenv("CHROMIUM"))
    page = browser.new_page(has_touch=True)
    page.set_default_timeout(120_000)
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    page.goto("http://127.0.0.1:" + os.getenv("PORT", "3000"))

    def check(condition):
        page.wait_for_function(
            "() => { const g = document.querySelector('.js-plotly-plot');"
            f"return g?.data?.length && ({condition}) }}"
        )

    check("g.data.length === 7 && g.layout.yaxis.scaleanchor === 'x'")
    check("g.data[1].line.dash === 'dash' && g.data[2].line.dash === 'dash'")
    check("g.data[0].line.dash === 'solid' && g.data[3].line.dash === 'solid'")
    check("g.data[4].marker.angleref === 'previous' && g.data[4].x.length > 0")
    plot = page.locator(".nsewdrag")
    box = plot.bounding_box()
    page.mouse.move(box["x"] + box["width"]/4, box["y"] + box["height"]/4)
    cursor = page.locator("#cursor")
    x, y = map(float, cursor.inner_text().split(","))
    assert abs(x + 1.5) < 0.05 and abs(y - 2) < 0.05
    page.mouse.move(0, 0)
    assert cursor.inner_text().strip() == ","
    page.locator(".nsewdrag").click(position={"x": 100, "y": 180})
    check("g.data.at(-2).x[0] !== 2 && g.data.at(-2).x[0] === g.data[3].x[0]")
    check("g.data.at(-1).x[0] === 0 && g.data.at(-1).y[0] === 0")
    page.get_by_label("Multiple trajectories").check()
    page.locator(".nsewdrag").click(position={"x": 150, "y": 130})
    check("g.data.at(-2).x.length === 2 && g.data[3].line.color !== g.data[4].line.color")
    page.get_by_label("Single trajectory").check()
    check("g.data.at(-2).x.length === 1")
    page.get_by_role("button", name="Clear orbits").click()
    check("!g.data.at(-2).x.length && !g.data.some(t => t.name === 'Orbit') && g.data.at(-1).x.length === 1")
    page.locator(".nsewdrag").click(position={"x": 100, "y": 180})
    check("g.data.at(-2).x.length === 1")
    page.locator("#density").fill("9")
    check("g.data[0].x.length === 480")
    page.get_by_role("button", name="Increase x maximum").click()
    check("g.layout.xaxis.range[1] === 4")
    page.get_by_role("button", name="Decrease λ minimum").click()
    page.wait_for_function("document.querySelector('#lambda').min === '-1'")
    page.get_by_role("button", name="Increase Final time").click()
    check("g.data[3].x.length === 1252")
    page.locator("#field").uncheck()
    check("g.data[0].x.length === 0")
    page.locator("#lambda").fill("0")
    check("g.data[2].x.every(x => Math.abs(x) < 1e-8)")
    page.locator("#equal").uncheck()
    page.locator("#xmin").fill("-5")
    page.locator("#xmin").press("Tab")
    check("g.layout.xaxis.range[0] === -5 && !g.layout.yaxis.scaleanchor")

    def edit(label, value):
        control = page.get_by_label(label, exact=True)
        control.fill(value)
        control.press("Tab")

    edit("Final time", "1.5")
    check("g.data[3].x.length === 77")
    edit("Final time", "0")
    page.get_by_role("alert").filter(has_text="Final time").wait_for()
    check("g.data[3].x.length === 77")
    edit("Final time", "24")
    check("g.data[3].x.length === 1202")
    edit("x maximum", "120")
    check("g.layout.xaxis.range[1] === 120")
    edit("x minimum", "40")
    check("g.layout.xaxis.range[0] === 40")
    page.locator(".nsewdrag").click(position={"x": 100, "y": 180})
    check("g.data[3].x[0] > 40")
    edit("x minimum", "")
    alert = page.get_by_role("alert")
    alert.filter(has_text="finite").wait_for()
    page.locator("#field").check()
    check("g.layout.xaxis.range[0] === 40 && g.data[0].x.length > 0")
    edit("x minimum", "2e3")
    edit("x maximum", "3e3")
    check("g.layout.xaxis.range[0] === 2000 && g.layout.xaxis.range[1] === 3000")
    page.locator(".nsewdrag").click(position={"x": 100, "y": 180})
    check("g.data[3].x[0] > 2000")
    page.locator("#lambda").fill("1")
    page.get_by_text("Trajectory unavailable", exact=False).wait_for()
    check("g.data.every(t => t.name !== 'Orbit') && g.data[0].x.length > 0")
    page.locator("#lambda").fill("0")
    check("g.data[3].x[0] > 2000")
    page.locator("#field").uncheck()
    page.locator("#trajectory").uncheck()
    page.locator("#nullclines").uncheck()
    check("g.data.slice(0,-1).every(trace => trace.x.length === 0)")
    edit("x minimum", "-3")
    edit("x maximum", "3")
    page.select_option("#examples", "3")
    check("g.data.at(-1).x.length === 3")
    assert page.locator(".parameter").count() == 3
    rhsx, rhsy = page.locator("#rhsx"), page.locator("#rhsy")
    rhsx.fill("x-k")
    rhsx.press("Enter")
    page.locator('[data-name="k"]').wait_for()
    rhsy.fill("y+1")
    rhsy.press("Tab")
    check("g.data.at(-1).x[0] === 1 && g.data.at(-1).y[0] === -1")
    assert rhsx.input_value() == "x-k" and rhsy.input_value() == "y+1"
    assert page.locator(".parameter").count() == 1
    page.locator("#param0").fill("2")
    check("g.data.at(-1).x[0] === 2")
    rhsy.fill("bad(y)")
    rhsx.click()
    page.get_by_text("Unknown call", exact=False).wait_for()
    check("g.data.at(-1).x[0] === 2 && g.data.at(-1).y[0] === -1")
    rhsy.fill("y")
    page.get_by_role("button", name="Apply equations").click()
    check("g.data.at(-1).x[0] === 2 && g.data.at(-1).y[0] === 0")
    page.select_option("#examples", "5")
    page.wait_for_function("!document.querySelector('.parameter')")
    check("g.data.at(-1).x[0] === 0")
    page.select_option("#examples", "1")
    page.locator("#lambda").wait_for()
    page.locator("#equal").check()
    page.locator("#trajectory").check()
    check("g.data.at(-2).x.length === 1 && g.layout.yaxis.scaleanchor === 'x'")
    page.get_by_role("button", name="Clear orbits").click()
    page.get_by_label("Multiple trajectories").check()
    check("!g.data.at(-2).x.length && g.layout.yaxis.scaleanchor === 'x'")
    plot.scroll_into_view_if_needed()
    box = plot.bounding_box()
    page.touchscreen.tap(box["x"]+box["width"]/2, box["y"]+box["height"]/2)
    check("g.data.at(-2).x.length === 1 && Math.abs(g.data.at(-2).x[0]) < 0.05")
    seed = plot.evaluate("el => el.closest('.js-plotly-plot').data.at(-2).x")

    def disable_equal():
        assert page.locator("#equal").is_checked()
        page.locator("#equal").uncheck()
        check("!g._fullLayout.yaxis.scaleanchor")
        plot.scroll_into_view_if_needed()

    check_gestures(page, plot, plot.bounding_box(), """() => {
        const g = document.querySelector('.js-plotly-plot')
        return [...g._fullLayout.xaxis.range, ...g._fullLayout.yaxis.range]
    }""", disable_equal)
    assert not page.locator("#equal").is_checked()
    assert plot.evaluate("el => el.closest('.js-plotly-plot').data.at(-2).x") == seed
    assert not errors, errors
    browser.close()
    print("Web interactions passed")
