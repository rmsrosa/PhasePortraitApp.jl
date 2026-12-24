"""Verify browser downloads and the plot-only print surface."""
import xml.etree.ElementTree as ET


def check_exports(page, click, name):
    with page.expect_download(timeout=15000) as vector:
        click("SVG")
    assert vector.value.suggested_filename == name + ".svg"
    root = ET.parse(vector.value.path()).getroot()
    assert root.tag.endswith("svg") and len(root.findall(".//{*}path")) > 0
    assert not root.findall(".//{*}image")
    with page.expect_download(timeout=15000) as source:
        click("TikZ")
    assert source.value.suggested_filename == name + ".tex"
    tex = source.value.path().read_text()
    assert r"\begin{tikzpicture}" in tex and r"\path[" in tex
    assert r"\includegraphics" not in tex and tex.strip().endswith(r"\end{document}")
    with page.expect_download(timeout=15000) as bitmap:
        click("PNG")
    assert bitmap.value.suggested_filename == name + ".png"
    png = bitmap.value.path().read_bytes()
    assert png.startswith(b"\x89PNG") and int.from_bytes(png[16:20], "big") == 2400
    page.evaluate("""() => {
        window.print = () => {
            const img = document.querySelector('#print-figure')
            window.printReady = img.complete && img.naturalWidth > 0
        }
    }""")
    click("PDF")
    page.wait_for_function("window.printReady", timeout=15000)
    assert not page.locator("#print-figure").count()
