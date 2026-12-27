# Static phase portrait prototype

Use the four tabs above the controls. **Planar system** shows phase portraits.
[**Phase line**](../../README.md#phase-line) draws the graph and all regular
orbits along the x-axis automatically. [**Non-autonomous**](../../README.md#time-dependent-scalar-equations)
plots time-dependent solutions with dashed levels for zero velocity and
zero acceleration. In [**Bifurcation**](../../README.md#bifurcation-diagrams),
tap to add a vertical orbit at the selected parameter. The arrows follow
the forward flow and the orbit stops just before a detected equilibrium.
The three views with selectable starts support [forward, backward and two-sided orbits](../../README.md#integration-direction).
In a phase portrait you can also toggle the [stable and unstable saddle
manifolds](../../README.md#saddle-manifolds) independently.

Tap the current example in any view to open a scrollable list. Swipe up
to reach the last entry or tap **Back to controls** to cancel.

In **Planar system**, choose an example or edit either equation directly. Try `y` and `-κ*x-b*y`
to explore a damped oscillator with two adjustable parameters. Press Enter,
Tab or click outside the field to apply an edit. Invalid input keeps the last
valid portrait.

In a tall window the plot appears above the controls. In a wide window
the controls appear on the left. Rotate the device or resize the window to
switch layouts. Tap empty space to set a starting point. Drag a trajectory
with one finger or the mouse to recompute it from a new start. Pinch to zoom and
move both fingers together to pan. The **Equal x and y units** option keeps the plot rectangle
stable by zooming both axes together. Turn it off to pinch horizontally
for x, vertically for y, or diagonally for both on a touchscreen. On a
trackpad, hold X or Y while pinching, or hold Option/Alt while scrolling
with two fingers to control both axes independently.
See [Navigating the plot](../../README.md#navigating-the-plot).
Swipe vertically to scroll the controls, or drag a slider horizontally
to change its value.
You can edit each parameter range, both axes and the final integration time
or use the adjacent arrows to step by one. See the [equation syntax](../../README.md#equation-syntax).

Choose **Quorum sensing** or **Bifurcation from infinity** from the
scalar examples. Tap a labeled bifurcation to see its coordinates.
Use [figure export](../../README.md#exporting-a-figure) at the bottom
of the controls to download SVG, PNG or TikZ source (.tex), or print to PDF.

## Local build

This is a separate Julia **build** environment. It follows the
[Strata compilation guide](https://github.com/dustinthomas/Strata.jl/blob/31da1fa9aaf7c3b2869395fac8ca11629715ff15/docs/src/guides/wasm.md)
and pins Strata by commit because it uses internal font helpers from
`examples/web/element_viewer`. Keep `LocalPreferences.toml` beside this project.
Use system FreeType on the build machine. Use Julia 1.12.7 explicitly for
these commands. No change to the Juliaup default or to the other projects
is required.

From this directory, with Julia 1.12.7 installed via Juliaup:

```sh
julia +1.12.7 --startup-file=no --project=. -e 'using Pkg; Pkg.instantiate()'
julia +1.12.7 --startup-file=no -O0 --project=. build.jl
python -m http.server --directory dist
```

Open the static site at http://localhost:8000/ in a WasmGC browser. The
HTTP server only delivers files. After loading, the viewer can run offline
in the same tab. Reloading the page requires the assets again.

## GitHub Pages

The published site is <https://rmsrosa.github.io/PhasePortraitApp.jl/>.
The [Pages workflow](../../.github/workflows/pages.yml) builds the viewer
and runs the numerical and Chromium tests on pull requests that affect it.
Pull requests cannot deploy. Merging changes does not publish them.

1. Once per repository, open [Settings → Pages](https://github.com/rmsrosa/PhasePortraitApp.jl/settings/pages)
   and choose **GitHub Actions** as the source under **Build and deployment**.
2. After review and merge, open [Actions → Publish WASM prototype](https://github.com/rmsrosa/PhasePortraitApp.jl/actions/workflows/pages.yml).
   Choose **Run workflow** on `main`.
3. Follow the deployment link in the workflow summary. Check that the
   experimental label appears and click in the plot to draw an orbit.

The manual run builds and tests the selected revision of `main` again.
Only the deployment job has Pages write permission. It publishes the tested
contents of `apps/wasm/dist/` with relative asset URLs. If compilation or
tests fail, the previous site stays online. To publish a fix, merge it and
run the workflow again.

## Diagnostics

Install Python Playwright and Chromium. Set `CHROMIUM` to the path to a
system Chromium, or install Playwright's browser with `playwright install chromium`.
Use a Julia 1.12.7 executable for the native reference.

```sh
JULIA="$(julia +1.12.7 -e 'print(joinpath(Sys.BINDIR,"julia"))')" python smoke.py
julia +1.12.7 -O0 --project=. probes.jl
python check_probes.py
```

The smoke test serves only the built files under `/PhasePortraitApp.jl/`.
It checks for requests outside that prefix and WebSockets, shuts down HTTP,
takes the browser offline, exercises the canvas and collects trajectory samples.
The test selects all seven planar systems from the Strata menu, changes each Duffing
slider separately, and switches between systems with the same parameter
values. It also edits custom equations, checks parameter discovery and
reordering, tries invalid input, scrolls the panel and exercises the stepper
buttons. Multiple starting points must survive a change of system.
Mobile viewport checks cover touch coordinates, field alignment, rotating
with an unfinished edit, and reaching the final time on a small screen. The browser tests exercise
trackpad modifiers, parallel swipes and directional pinches with translation. They check
all four axis limits and verify that navigation reuses the cached orbit.
After the browser exits, native Julia recomputes the recorded trajectories
using the same initial points, durations and parameters. The maximum absolute
coordinate difference must be below 1e-8. The saddle case uses one time unit
because its unstable coordinate grows exponentially.

The independent probes are exploratory. Unsupported entries leave diagnostics in
`probes/*.log`. Pass names such as `adaptive original` to compile a subset.

## Runtime parser test

With the same environment and Playwright installation, run:

```sh
julia +1.12.7 --startup-file=no -O0 --project=. build_parser.jl
python check_parser.py
```

This builds only `probes/equations.wasm`. Chromium sends pairs of UTF-8
strings through linear memory to the shared `PlanarSystem` constructor.
The test assigns parameters 1, 2, … in discovery order, evaluates both
components at (2, −0.5), and checks the parameter count and results.
It tries invalid input first to check that the same instance remains
usable after errors. The probe does not need the font atlas or a server.

With Julia 1.12.7 and WasmTarget 0.8.1 the standalone parser and evaluator
compiled to 224,263 bytes. Chromium 156 passed 14 valid equation pairs and
22 rejection cases. This size is for the standalone module only.

This probe tests user-entered strings separately. The static viewer uses
the same Julia parser when loading an example or applying an edit.

## Reproducing the upstream baseline

Using the same Julia executable, Node 22 or later and a clean Strata checkout
at the revision in Project.toml, run from Strata's root:

```sh
julia +1.12.7 --project=examples/web/science -e 'using Pkg; Pkg.instantiate()'
julia +1.12.7 -O0 --project=examples/web/science examples/web/science/build.jl flux
node examples/web/science/bundle.mjs flux
python /path/to/PhasePortraitApp.jl/apps/wasm/check_flux.py build/web/flux/flux.html
```

## Design and scope

The browser uses the desktop `viewer.jl` layout, layer controls, clipping,
dashes, arrows, marker drawing and coordinate transforms. The Strata dropdown
loads Van der Pol, the damped pendulum, Duffing, the Hopf normal form,
the linear saddle, Nine equilibria and Two-species populations from the
shared `EXAMPLES` list. Changing systems restores
the new example's parameter defaults and keeps the starting points, duration,
grid and layer settings. The panel shows one slider per parameter, including
six for Two-species populations and none for the saddle.

Strata renders one 1100 × 800 frame on the CPU. The browser splits it
at the gutter into a 740 × 800 plot and a 360-pixel-wide control panel.
CSS arranges and scales the two canvases according to the viewport.
A ResizeObserver sends the available panel height back to Strata, so the
scrollbar and text fields track the visible area. Both canvases share the
same viewer and cached orbits. The browser runs the same `controls!`
function as the native viewer. Strata
reserves the input rectangles. After layout, `editor.jl` sends their position,
label and current value to the host, which places native HTML text fields
over the scaled canvas. This gives the browser control of the caret, selection,
clipboard and text composition. Committed text crosses the worker boundary
as UTF-8. Julia applies the shared parser and validates the limits and time.
The host never evaluates the equations.

Text inputs use browser fonts. Strata slider labels use the baked atlas,
including basic Greek letters. Other scripts may show a fallback glyph on
the canvas even if they display correctly in the text boxes.

[Element Viewer](https://github.com/dustinthomas/Strata.jl/tree/31da1fa9aaf7c3b2869395fac8ca11629715ff15/examples/web/element_viewer)
supplies the font-atlas codec and system-info overlay. The
[science examples](https://github.com/dustinthomas/Strata.jl/tree/31da1fa9aaf7c3b2869395fac8ca11629715ff15/examples/web/science)
demonstrate a shared view with a browser-specific entry point. The baked
atlas replaces runtime FreeType access. Framebuffer copies and Julia path
allocations still cost memory. The host draws on demand in a worker and
coalesces pointer motion. It does not run a continuous animation loop.

### Investigation

The [WasmTarget showcase](https://grouptherapyorg.github.io/WasmTarget.jl/showcase/)
uses out-of-place Tsit5 with static vectors for Lorenz. The
[support matrix](https://grouptherapyorg.github.io/WasmTarget.jl/support/)
also lists in-place solves for small, concretely typed systems. The
`adaptive` probe tests that first recipe with our velocity function.
`original` tests the native integration path, including its mutable budget,
error checks and path conversion. Run this additional command before
`check_probes.py` to test the target-local adaptations separately:

```sh
julia +1.12.7 -O0 --project=. probes.jl --adapted slot curves original
```

- The Julia frontend behind `Meta.parse`, PCRE behind `occursin` with a
  regex, and indirect calls through `Vector{Any}` fail closed-world checks.
  Floating-point powers, the recursive Term evaluator and typed exception
  handling work on the tested paths. A stack trace import must return a
  non-null JS value when an exception is thrown.
- The `parser` and `regex` entries in `probes.jl` intentionally exercise
  the old unsupported dependencies as negative controls. The shared
  arithmetic parser in `src/parser.jl` constructs Term nodes directly
  and never interns parameter names as symbols.
- The native cache's visibility flags are runtime values. Even a field-only
  call to `layers!` pulls in the solver and Contour during compilation. The
  `slot` probe isolates cache reuse and invalidation. The interpolator in
  Contour 0.6.3 needs a concrete vertex type. The overlay calls its existing
  marching-squares implementation with `Point` for the app's aligned grids.
- The default trim patch for `time_ns()` returns zero. A real elapsed-time
  check requires an import. The browser worker supplies `performance.now()`.

## Numerical contract and next steps

The build stays outside `src/`. WasmTarget overlays specialize the parameter
vector copy, the contour entry point, the clock and solve budget copying.
The shared Julia engine constructs a two-component in-place ODEProblem
and returns explicit coordinate pairs. Each solve budget holds a read-only
system and independent counters. Native Julia and WebAssembly use the same
adaptive Tsit5 settings, with a relative tolerance of 1e-7, scale-dependent
absolute tolerance, 30,000-iteration cap and elapsed time budget. The
manifold tracer checks the viewport after each accepted step.

Broader browser testing and a CPU versus WebGL2 comparison remain open.

## Original prototype measurements

One Linux cloud run used Julia 1.12.7, Strata 1.3.0 at the pinned revision,
WasmTarget 0.8.1, OrdinaryDiffEqTsit5 2.1.6, Contour 0.6.3, StaticArrays
1.9.26 and headless Chromium 156.0.8078.79. The default Juliaup release
remained 1.13.5. The upstream Flux rebuild took 322 seconds after
instantiation and emitted 260,936 bytes of WasmGC. The browser displayed
the WebGL2 demo and selected item 5 on click.

The prototype's timed compiler call took 846 seconds including optimization,
excluding dependency installation, startup and atlas baking. A cold package
precompile took roughly eight minutes. Some experiments ran concurrently.
Treat these as observations, not a CI time guarantee.

| Static asset | Bytes |
| --- | ---: |
| app.wasm | 939,715 |
| atlas.bin | 1,694,468 |
| HTML and two JavaScript files | 4,628 |
| Total | 2,638,811 |
| ZIP with deflate level 9 | 686,046 |

In a local HTTP run the first frame arrived 464 ms after the host started.
Drawing and copying that first frame in the worker took 233 ms. The median
of 12 cached pointer updates was 26.85 ms. A new seed took 48.3 ms and
changing λ took 40.0 ms, including rendering. These worker times exclude
message transit, test readback and display. Startup varied across runs.
The smoke test counted solver clock calls on fresh solves and none on
cached pointer updates. It also exercised multiple orbits, changing time,
clearing, and hiding field pixels. The server was stopped and Chromium
was offline during interaction. Only Chromium was tested.

Maximum absolute difference over both coordinates at 1,201 saved times
per orbit, relative to native Julia 1.12.7 through `layers!`, t = 0 to 24:

| λ | Initial point (rounded) | Max difference |
| ---: | --- | ---: |
| 1 | (2, 0) | 1.84e-12 |
| 1 | (0.894410, 1.043478) | 1.22e-15 |
| 2.28125 | (0.894410, 1.043478) | 3.09e-12 |

The standalone probes used three scalar input triples each. These are
spot checks, not bounds on arbitrary trajectories or contour geometry.

| Probe | WASM bytes | Browser comparison |
| --- | ---: | --- |
| Shared velocity, second component | 93 | Exact |
| Adaptive Tsit5 with static vectors | 355,299 | Final x within 5.11e-15 |
| Vector field | 101,288 | Sampled arrow tip x exact |
| Contour with concrete vertex type | 117,378 | 4, 4 and 2 paths, matching native |
| Van der Pol and Newton saddle roots | 3,125 and 57,748 | One root each |
| Fixed-point cache slot | 58,656 | Reuse and invalidation passed |
| Evaluator and original polynomial probe | 52,487 and 53,625 | Exact |
| Powers and exceptions | 17,666 and 5,085 | Exact |
| Unpatched clock | 48 | Compiled but always zero |

The direct `original`, `curves`, `caching`, `dispatch`, `regex` and `parser`
probes failed compilation for the reasons above. The integrated build
uses the adapters and successfully runs those numerical layers. It does
not attempt dynamic dispatch, regex matching or Julia source parsing in
the browser.
