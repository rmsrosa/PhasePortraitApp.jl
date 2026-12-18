"""Send UTF-8 equation pairs into a single WasmGC instance in Chromium."""
import base64
import math
import os
from pathlib import Path

from playwright.sync_api import sync_playwright

wasm = Path(__file__).parent / "probes" / "equations.wasm"
with sync_playwright() as pw:
    browser = pw.chromium.launch(executable_path=os.getenv("CHROMIUM"))
    page = browser.new_page()
    page.evaluate("""async data => {
        const bytes = Uint8Array.from(atob(data), c => c.charCodeAt(0));
        const {instance} = await WebAssembly.instantiate(bytes, {
            dart: {stackTraceGetCurrent: () => new Error().stack}
        });
        const ex = instance.exports;
        const encoder = new TextEncoder();
        window.solvePair = ([first, second]) => {
            const a = encoder.encode(first), b = encoder.encode(second);
            ex.reserve_input(Math.max(16, a.length + b.length));
            const memory = new Uint8Array(ex.memory.buffer);
            memory.set(a);
            memory.set(b, a.length);
            const n = ex.equations(a.length, b.length, 2, -0.5);
            if (n < 0) return null;
            return [n, ...new Float64Array(ex.memory.buffer, 0, 2)];
        };
    }""", base64.b64encode(wasm.read_bytes()).decode())

    # x=2, y=-0.5. Parameter values are their one-based discovery indices.
    valid = [
        ("y", "λ*(1-x^2)*y-x", (1, -0.5, -0.5)),
        ("λ*x + β_2*y - λ", "2β_2 + δ₁*pi", (3, 0, 4 + 3*math.pi)),
        ("-x^2", "2^3^2", (0, -4, 512)),
        ("2^-2", "1/2x", (0, 0.25, 0.25)),
        ("2(x+1)^2", " 1_000.0_5 ", (0, 18, 1000.05)),
        ("(x+1)y", "sin(x)cos(y)", (0, -1.5, math.sin(2)*math.cos(-0.5))),
        ("2exp(y)", "1.e2", (0, 2*math.exp(-0.5), 100)),
        ("1f-3", "x^2 + 3y", (0, 0.0010000000474974513, 2.5)),
        ("1e-250", "1e250", (0, 1e-250, 1e250)),
        (".5", "-2.5E-3", (0, 0.5, -0.0025)),
        ("sqrt(abs(y))", "sin(π/2) + cos(0)", (0, math.sqrt(0.5), 2)),
        ("log(exp(y))", "tan(y)+tanh(x)", (0, -0.5, math.tan(-0.5)+math.tanh(2))),
        ("λ"*256, "x", (1, 1, 2)),
        ("("*64 + "x" + ")"*64, "y", (0, 2, -0.5)),
    ]
    invalid = ["", " ", "x +", "1e309", "1e-", ".", "x(y)", "sin()", "cos", "true",
               "Inf", "NaN", "1.2.3", "0x10", "run(x)", "a=1", "Base.exit()", "@eval x", "x; y",
               "x\0", "λ"*257, "("*65 + "x" + ")"*65]
    for expr in invalid:
        result = page.evaluate("window.solvePair", ["z", expr])
        assert result is None, (expr, result)
    for first, second, expected in valid:
        result = page.evaluate("window.solvePair", [first, second])
        assert result is not None and all(
            math.isclose(a, b, rel_tol=1e-14) for a, b in zip(result, expected, strict=True)
        ), (first, second, result, expected)
    print(browser.version, wasm.stat().st_size, "bytes,", len(valid), "valid pairs,",
          len(invalid), "rejections passed")
    browser.close()
