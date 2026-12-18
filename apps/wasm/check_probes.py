"""Exercise standalone WasmGC probe exports in Chromium, including compile-only traps."""
import base64
import os
from pathlib import Path

from playwright.sync_api import sync_playwright

with sync_playwright() as pw:
    browser = pw.chromium.launch(executable_path=os.getenv("CHROMIUM"))
    page = browser.new_page()
    print(browser.version)
    # The equation parser has a separate string-based ABI and check_parser.py.
    probes = sorted(p for p in (Path(__file__).parent / "probes").glob("*.wasm")
                    if p.name != "equations.wasm")
    assert probes, "Compile probes.jl first"
    failures = []
    for path in probes:
        result = page.evaluate("""async ([name, data]) => {
          try {
            const bytes = Uint8Array.from(atob(data), c => c.charCodeAt(0));
            const {instance} = await WebAssembly.instantiate(bytes, {
              clock: {now: () => performance.now()},
              dart: {stackTraceGetCurrent: () => new Error().stack, print: () => {}, stringFromAsciiBytes: () => ""}
            });
            const fn = instance.exports[name];
            const t = performance.now();
            const value = fn(2, 0, 1);
            const ms = performance.now()-t;
            const second = fn(1.5, -0.25, 0.5);
            const third = fn(-1, 0.25, 0);
            return {values: [value, second, third], ms};
          } catch (e) { return String(e); }
        }""", [path.stem, base64.b64encode(path.read_bytes()).decode()])
        if isinstance(result, dict):
            native = list(map(float, path.with_suffix(".txt").read_text().split()))
            result["max_error"] = max(abs(a-b) for a, b in zip(result["values"], native, strict=True))
        print(path.stem, path.stat().st_size, result)
        if not isinstance(result, dict) or (path.stem != "clock" and not result["max_error"] < 1e-8):
            failures.append(path.stem)
    browser.close()
    assert not failures, failures
