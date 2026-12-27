# PhasePortraitApp.jl

[![App online](https://img.shields.io/badge/app-online-orange.svg)](https://rmsrosa.github.io/PhasePortraitApp.jl/)
[![CI](https://github.com/rmsrosa/PhasePortraitApp.jl/actions/workflows/test.yml/badge.svg?branch=main)](https://github.com/rmsrosa/PhasePortraitApp.jl/actions/workflows/test.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE.md)
![GitHub repo size](https://img.shields.io/github/repo-size/rmsrosa/PhasePortraitApp.jl)

Explore planar phase portraits, phase lines, time-dependent scalar equations
and bifurcation diagrams in a browser
or a native Strata window. All versions use the same Julia engine and start with the
Van der Pol oscillator.

```math
\dot{x} = y, \qquad \dot{y} = \lambda (1-x^2)y - x
```

## Getting started

For a quick start, open the [experimental WebAssembly app](https://rmsrosa.github.io/PhasePortraitApp.jl/)
in a browser with WasmGC support. It runs locally without a Julia installation.

To run Genie or native Strata, install [Juliaup](https://julialang.org/install/), then run these
commands from the repository root. Julia 1.12 is the intended minimum. Use the
current stable release for development.

```sh
juliaup add release
juliaup default release
julia --project=. -e 'using Pkg; Pkg.instantiate(); Pkg.test()'
```

Choose Genie or native Strata. Each environment resolves the core from this checkout.
The first launch may take several minutes to download and compile dependencies.

### Browser

```sh
julia --project=apps/genie -e 'using Pkg; Pkg.instantiate()'
julia --project=apps/genie apps/genie/app.jl
```

Open http://127.0.0.1:3000 in a browser with JavaScript and WebSockets enabled.
Set `PORT` or `HOST` before launching to change the listener. Use a trusted
network as the development server has no authentication. Stop it with Ctrl+C.

### Native window

```sh
julia --project=apps/strata -e 'using Pkg; Pkg.instantiate()'
julia --project=apps/strata apps/strata/app.jl
```

On macOS, if the default OpenGL renderer prints a `GLD_TEXTURE_INDEX_2D`
warning or graphics are missing, try the CPU renderer. This opens the same
interactive window.

```sh
julia --project=apps/strata apps/strata/app.jl --backend=cpu
```

### Experimental static browser build

The [WebAssembly build](apps/wasm/README.md) reuses the Strata view and editor.
In portrait orientation the plot sits above the controls. In landscape they
sit side by side. Rotate the device or resize the window without losing your
orbits. Swipe vertically or scroll the controls to reach the axes, layers
and final time. You can also use Tab to move between text fields.
[GitHub Pages releases](apps/wasm/README.md#github-pages) are manual, so the
published version can lag behind this checkout.

## Choosing or editing a system

In the browser prototype and Strata, tap or click the current example to see
the list for that view. Swipe up or scroll down for more examples. Choose
**Back to controls** to close the list without changing the system.

Load the Van der Pol oscillator, damped pendulum, Duffing oscillator, Hopf
normal form, linear saddle, **Nine equilibria** or **Two-species populations**.
Each example loads its own parameter defaults. The axes, starting points and
integration time stay in place.

In **Two-species populations** the equations are

- x′ = (λ − ax − by)x
- y′ = (μ − cx − dy)y

The defaults λ = μ = 2, a = d = 1 and b = c = 0.5 model competition with
coexistence at (4/3, 4/3). All six sliders allow both signs. Try negative b
or c to change how one species affects the other.

Edit either right-hand side and press **Enter** or
**Tab**, click outside the field or choose **Apply equations**. For example, try `y` and `-k*x-b*y`.
Two sliders appear for `k` and `b`. A name used in both equations gets one
slider. New parameters start at 1 with limits −5 and 5. Editing a formula
preserves values and limits for names still present. Scroll the controls to
reach additional sliders. Invalid syntax leaves the last valid system active.

### Equation syntax

The shared Julia parser builds an arithmetic tree directly. It never executes
the text as Julia code. Both equations share the same parameter list, ordered
by first appearance across the two fields.

- Use `x` and `y` for the coordinates and `pi` or `π` for the constant.
  Parameter names start with a letter or underscore and can include numbers.
  Greek letters work, as in `λ*(1-x^2)*y-x`. Check slider names for typos.
- Use decimal numbers such as `.5`, `1_000` or `2.5e-3`. For a parameter
  named `e`, write `2*e` to distinguish it from an exponent.
- Use `+`, `-`, `*`, `/`, `^` and parentheses. Powers associate to the
  right. For example, `2^3^2` is 512 and `-x^2` means `-(x^2)`.
- Prefer explicit multiplication, especially between names. The parser reads
  `xy` as one parameter. It also accepts `2x`, `2(x+1)` and `(x+1)y`.
  As in Julia, `1/2x` means `1/(2*x)`.
- The single-argument functions are `sin`, `cos`, `tan`, `tanh`, `exp`,
  `log`, `sqrt` and `abs`. Write the opening parenthesis directly after
  the name, as in `sin(x)`.
- Each field accepts at most 256 characters. The parser limits recursive
  nesting to 64 levels. Incomplete expressions and unsupported syntax keep
  the last valid portrait.

## Phase line

Choose **Phase line** to study a single autonomous equation
`x′ = f(x)`. Edit the expression for `f(x)` and press Enter, Tab or **Apply
equation**. Names other than `x` become parameters. Use the time-dependent
view for `t`. Keep zero in the vertical range to see the phase line.

The dashed graph of `f` is visible by default. Turn off **Show graph y = f(x)**
to keep just the phase line and its fixed points in the plot and in exports.

Each regular interval has a single orbit. Read it from
the past end to the arrowhead at the future end. Flow goes right where
the graph is positive and left where it is negative. The app draws these
orbits automatically, leaving gaps at both ends so the arrows and fixed
points stay separate. The outer intervals extend toward the plot edges.

Try **Bistable cubic** with `a = 1`. The four orbits point away from 0 and
toward −1 or 1. In **Semistable equilibrium**, the arrows point right on
both sides of the root even though the graph touches the axis there.

## Time-dependent scalar equations

Choose **Non-autonomous**. Enter
`f(t,x)` for the equation `x′ = f(t,x)`. Time runs horizontally and state
vertically. Click or tap an empty point `(t₀, x₀)` to add a solution. By default,
the solver runs in both directions for 12 time units each way. Use
**Duration**, **Integration direction** and the single or multiple trajectory
controls to change this.

The field and the two dashed levels have independent switches.

- **Direction field** draws normalized arrows parallel to `(1, f(t,x))`.
- **Long dashes** mark `x′ = f(t,x) = 0`, where solutions have a horizontal tangent.
- **Short dashes** mark `x″ = fₜ(t,x) + fₓ(t,x) f(t,x) = 0`. A change of
  concavity along a solution indicates an inflection point.

Try **Linear ramp** with `x′ = t-x`. The two levels are the parallel lines
`x = t` and `x = t-1`. The solution through the origin is
`x(t) = t-1+exp(-t)`. Switch to **Periodic forcing** to explore curved levels.

Both scalar views retain their own equation, parameters and bounds when
you switch views. They support the same gestures, styles and figure exports
as the planar view.

### Numerical interpretation

The phase line samples 1,024 intervals, refines sign changes and checks local
minima of the absolute value for repeated roots. For a smooth autonomous
scalar equation the sign between two roots determines the entire orbit
in state space. No finite integration time is needed.

The time-dependent solver uses the planar system `(t′,x′) = (1,f)`. The
second derivative is evaluated by propagating the direction `(1,f)` through
the arithmetic expression. Both levels use a 202 × 202 grid. For a level
of one sign the app also checks for tangencies on parallel slices.
A level that vanishes everywhere has no isolated curve to display. Numerical
sampling can miss closely spaced roots and narrow or degenerate branches.
At poles or nonsmooth points, check the equation's domain and differentiability
before interpreting the curves.

## Plot styles and equilibrium inspection

**Classic** keeps the original colors and markers. Choose **Strogatz** for
a light background with dark equilibrium symbols and teal curves, or
**Monochrome** for a grayscale plot. Both styles work in all four views.

In **Planar system**, load **Nine equilibria** and try clicking or tapping
the origin. The inspector shows a saddle with eigenvalues 1 and −1.
Inspecting a marker preserves your trajectories. Click elsewhere on the
plot to set a starting point.

| Marker | Planar linearization |
| --- | --- |
| ● Filled | Sink, including stable nodes and foci |
| ○ Open | Source, including unstable nodes and foci |
| ◐ Half-filled | Saddle |
| ◆ Diamond | Nonhyperbolic or inconclusive |

**Arrow placement** controls the markers on trajectories in all views
except the phase line, which always places an arrow at the future end.

- **Spread** picks the visible sample farthest from the start, then adds
  well-separated samples up to six tips. This is the original Classic behavior.
- **Arc length** spaces tips evenly along the visible curve, measuring each
  coordinate relative to its axis span. **Orbit arrows** requests one to six
  tips. Short paths and overlapping revolutions can show fewer.
- **End only** puts one tip at the last visible point in increasing time.
  With **Backward** this is the starting point if visible. With **Both** the
  two halves share a single end arrow.

Classic starts with **Spread**. Strogatz and Monochrome start with **Arc length**
and also offer **Arrow size**. An explicit placement choice applies across
styles and views. It leaves the direction field and saddle manifolds unchanged.

## Bifurcation diagrams

Choose **Bifurcation**. For the scalar
equation `x′ = f(x, λ)`, the horizontal axis is the parameter and the
vertical axis is the equilibrium value of x. Switching back to **Planar
system** restores your equations, axes and starting points.

Start with the supercritical pitchfork `λ*x-x^3`. For λ < 0 the origin is
stable. For λ > 0 it is unstable and two stable equilibria appear at
x = ±√λ. The other examples are a saddle-node, a transcritical bifurcation,
a subcritical pitchfork, a pitchfork with hysteresis and an imperfect pitchfork.

In **Strogatz** and **Monochrome**, solid curves indicate stable equilibria,
dashed curves indicate unstable equilibria and diamonds flag inconclusive
linearizations. Enable **Parameter slice** to move a vertical line through
the diagram. The app solves for equilibria at the selected parameter,
showing stable roots as filled circles and unstable roots as open circles.
Try **Pitchfork with hysteresis** at λ = −0.1 to see three stable and
two unstable equilibria.

1. Edit the right-hand side and press **Enter**, **Tab** or **Apply equation**.
   Use the [equation syntax](#equation-syntax) with x and at least one
   parameter. The planar variable y is unavailable in this view.
2. Choose **Sweep parameter** and set its minimum and maximum. Set the
   vertical x limits or pan and zoom directly on the diagram.
3. For `λ*x-x^3+a`, sweep λ and change **Fixed a** to see the broken
   symmetry. Switch to a to sweep it at fixed λ. Each parameter retains
   its own sweep interval and fixed value.

Click or tap the diagram to start an orbit at the selected
parameter and x. The parameter stays fixed, so both the field and the
orbit arrows point vertically. For the supercritical pitchfork, try
(1, 0.25) and (1, 1.75) to approach x = 1 from opposite sides.
**Multiple trajectories** is selected initially. To align orbits vertically,
click once, enable **Hold parameter**, then click at different heights. Each
click uses the exact parameter of the last start. If there are no starts,
the next click sets the parameter. Turn the hold off to choose another line.
When dragging an existing orbit with the hold on, only its initial height
changes. **Single trajectory** releases the hold and replaces the orbit when
you click an empty spot. **Clear orbits** removes all starts.
Use **Grid density**, **Direction field** and **Trajectory** independently
of the phase portrait. Changing the equation, example or sweep clears the
diagram starts. Editing fixed values recalculates their orbits.

The diagram samples equilibria where f vanishes. A negative derivative
with respect to x indicates linear stability and a positive one indicates
instability. **Inconclusive linearization** marks a flat, poorly resolved
or otherwise ambiguous slope. These points can include bifurcations but
do not establish that one occurs. Nonlinear stability can require
additional analysis.

### Inspecting bifurcations

Click or tap a labeled point to see its estimated coordinates in
(parameter, x) order without changing the orbits. In Strogatz and Monochrome,
a half-filled circle marks a semistable root at a detected fold or crossing.
A diamond by itself means the linearization is inconclusive.

| Label | Local behavior |
| --- | --- |
| **SN** | Saddle-node (fold). Two equilibria meet and disappear. |
| **TC** | Transcritical. Two branches cross and exchange stability. |
| **PF** | Pitchfork. A pair of branches meets a third. Inspect the marker to distinguish supercritical and subcritical cases. |

The estimates assume a smooth scalar equation. They are candidates for
local bifurcations. They do not prove a global change in the dynamics.

### Quorum sensing

Choose **Quorum sensing** for a dimensionless illustration of collective
switching. Here x is the signal concentration, ρ is the population density
and a is the baseline production rate per individual.
The signal promotes its own production through a saturating response.

```math
\dot{x}=\rho\left(a+\frac{x^2}{1+x^2}\right)-x.
```

The sweep starts on ρ with **Fixed a** set to 0.05, so both folds are
visible immediately. Choose **Strogatz**, enable **Parameter slice** and
move it to ρ ≈ 2.
Try vertical orbits starting near x = 0.4 and x = 1.0. They approach
different attracting equilibria at the same density. The unstable middle
branch separates the two outcomes. Slowly increasing density from the low
state gives a switch near ρ = 2.298. On decreasing density from the high
state the switch occurs near ρ = 1.809. The coefficients illustrate
hysteresis and are not fitted to measurements.

### Bifurcation from infinity

In **Bifurcation from infinity**, the equation is

```math
\dot{x}=\lambda x^3-x.
```

The origin remains stable for every λ. For λ > 0 two unstable equilibria
lie at ±1/√λ. As λ decreases toward zero, widen the vertical limits to
follow them beyond the initial window. For example, at λ = 0.01 they
are at ±10. With the reciprocal coordinate z = 1/x the nonzero equilibrium
condition becomes z² = λ. The dashed guide at λ = 0 marks that limit
for this example only. There is no finite bifurcation at (0, 0).

## Exporting a figure

Select **SVG**, **PNG**, **PDF** or **TikZ** beside the version in Genie or at the
bottom of the controls in Strata and WebAssembly. The export draws just
the plot at the current limits, with the selected layers, style and arrows.
The square output uses a fresh layout, so its aspect can differ from the
window. **Equal x and y units** still applies to phase portraits.

- SVG keeps vector paths. PNG produces a 2400 × 2400 image.
- In the browsers, PDF opens the print dialog. Select **Save as PDF** and
  disable browser headers and footers. The WASM app works offline after loading.
- TikZ saves an editable, standalone LaTeX drawing with the current plot
  geometry. Compile the downloaded file with, for example,
  `pdflatex phase-portrait.tex`. Install the `standalone` class and PGF/TikZ,
  including its `svg.path` library for browser exports.
- Native Strata saves files in the current working directory.
  The name starts with `phase-portrait`, `bifurcation-diagram`, `phase-line`
  or `time-dependent`. Repeated
  exports add a number to preserve earlier files.

## Integration direction

Scroll to **Integration direction** in views with selectable starts.
**Forward** is the default in the planar and bifurcation views. **Backward** shows the history leading to the selected point.
**Both** follows the orbit on each side of the point. Arrowheads always
point in the direction of increasing time. Each view remembers its own
setting.

In a phase portrait, **Final time** is a positive duration for each
selected direction. With a value of 5, **Both** integrates from 0 to −5
and from 0 to 5. If one solve fails, the other curve remains visible.
On a bifurcation diagram, each direction stops at the edge or just short
of the nearest equilibrium or barrier. **Estimated time** covers the
selected segment, including both parts when **Both** is active.

## Saddle manifolds

In **Planar system**, load **Linear saddle** and enable both layers under
**Saddle manifolds**. The solid stable branches follow the y-axis toward
the saddle. The dashed unstable branches follow the x-axis away from it.
Try **Duffing oscillator** to see the unstable branches spiral toward
the two sinks. The toggles work independently of trajectories, and
**Clear orbits** leaves the manifolds visible.

The engine traces both sides of each real saddle eigendirection.
It starts close to the saddle, then uses adaptive Tsit5 backward on stable
branches and forward on unstable branches. The trace ends on leaving the
viewport or after 24 times the reciprocal of the absolute eigenvalue.
Changing the viewport recomputes the branches. Adjusting orbit duration,
visibility, direction or starting points reuses the cached branches.

These are finite numerical approximations. Near tangencies, very weak
saddles or connecting orbits, small errors can grow along a branch. A
warning indicates incomplete tracing if a solve fails or the work budget
is reached. A plotted connection alone cannot establish a heteroclinic
or homoclinic orbit.

## Navigating the plot

Move two fingers together to pan. Spread them to zoom in or pinch them
to zoom out. The four axis fields update together. The selected orbits
keep their model coordinates during navigation.

In **Planar system**, **Bifurcation** and **Non-autonomous**, click or tap
empty space to set a starting point. To move an orbit, press on or close to
the curve and drag with the mouse or one finger. The pointer becomes its
new starting point and the solution is recomputed as you move. The other
orbits keep their positions and colors. A click on a curve without dragging
leaves it unchanged. The automatic **Phase line** has no movable starts.

With **Equal x and y units** on, gestures zoom both axes by the same factor. This
keeps the plot rectangle stable and a unit the same size on each axis.
Editing one interval by hand can still change the shape of the plot.

Turn off **Equal x and y units** for directional zoom.

- **Touchscreen or native Strata trackpad** — Pinch horizontally for x,
  vertically for y, or at 45° for both. At intermediate angles the axis
  closer to the direction of motion gets the full zoom. The other axis
  gets a fraction of the logarithmic zoom based on the angle.
- **Trackpad in Genie or WASM** — Browsers typically report a pinch as a
  single magnification without finger positions. Hold **X** or **Y** while
  pinching over the plot to choose one axis. Alternatively, hold **Option**
  (**Alt**) and slide two fingers together. Horizontal motion zooms x and
  vertical motion zooms y. Move diagonally to control both axes, or reverse
  the motion to undo the zoom.

On a trackpad, keep the pointer over the plot. **Ctrl + scroll** zooms
around the pointer in all three apps. With **Equal x and y units** off, add
**Shift** for x or **Alt** (**Option** on a Mac) for y. Scrolling over the
controls moves the form. Native Strata requests trackpad contacts from
SDL2 at startup on macOS. If the driver does not send contacts, use
**Ctrl + scroll**.

## Using the portrait

- Clicking empty space replaces the starting point in **Single trajectory**
  and adds an orbit in **Multiple trajectories**. Returning to single
  mode keeps the latest point. **Clear orbits** removes all starting points.
- **Show starting points** is on by default. Turn it off to hide the solid
  dots in plots and exports while retaining the orbits and arrows.
- **Cursor** shows the coordinates under the pointer and clears outside the
  plot. Both equations appear on separate lines above the controls.
- Arrowheads on the orbits indicate forward time. In Classic, starting dots and
  curves use matching colors from a repeating five-color palette.
- Type values directly or use the up/down arrows to change a limit or the
  final time by one unit. Set **Final time** to a finite, positive number to
  set the duration in each direction (default 24). Incomplete or invalid edits
  keep the last valid time.
- Set limits for each slider. Narrowing a range clamps its value to the
  nearest endpoint if needed. For Van der Pol, λ starts at 1 in [0, 5]. At zero the trajectories are circles in equal units.
  At one, start near the origin and watch the orbit approach a limit cycle.
- Enter finite axis limits in increasing order with a finite span. Invalid or
  incomplete edits leave the last valid view in place. The Equal x and y units option preserves
  the limits and centers the plot within the available space.
- In **Nine equilibria**, trajectories in the four outer corners escape in
  finite time. If the solver stops because the solution grows unstable or
  the required step becomes too small, the app shows the finite steps it
  accepted and flags the partial orbit. If the solve exceeds its work
  budget, the other layers remain available.
- **Grid density** sets the number of field samples per axis (5 to 41,
  default 19). In Classic, pink markers show fixed points. Clearing trajectories
  leaves these markers in place.
- Toggle the trajectories, direction arrows and nullclines independently.
  Dashed or dotted nullclines mark where the respective velocity components vanish.
  Trajectories use solid lines.

## Numerical design

`src/PhasePortraitApp.jl` defines the model, immutable view settings and a
per-viewer cache for the current selection. The OrdinaryDiffEqTsit5 solver integrates with
adaptive steps and samples the solution at evenly spaced times
including the endpoint. The target spacing is 0.02 time units, with at most
6,001 plotted points per direction to keep long integrations responsive. The field
uses unit directions scaled to the viewport and skips equilibria. Contour.jl
extracts the zero levels of both velocity components on a 202 × 202 grid.
The Van der Pol fixed point is known exactly. For other systems the engine
searches a 32 × 32 grid for sign changes in both components and refines
candidates with Newton iterations. It can miss nearby or degenerate roots
and does not trace continua of equilibria. Interpret plots near singularities
with care. A nonfinite sample suppresses that component’s nullclines, and
discontinuities can look like zero crossings.

`src/stability.jl` estimates the planar Jacobian by centered differences
at two scales and checks one-sided agreement. The eigenvalues describe
local linear behavior. Near-zero real parts, uncertain derivatives and
nearly coincident eigenvalues can prevent a finer classification. Purely
imaginary eigenvalues alone cannot establish a nonlinear center.

Adding a starting point reuses the other trajectories. Changing the final
time recomputes all selected trajectories. Density affects only arrows. Axis changes
invalidate the sampled field, nullclines and fixed points. Changing an
equation or a parameter value invalidates every layer. A hidden layer is
computed only when requested again. Each frontend
handles its own screen coordinates, input events and drawing.

`src/bifurcation.jl` reuses the arithmetic parser and evaluates the scalar
equation directly. It scans a 401 × 401 grid in both directions, refines
sign changes by bisection and checks local minima of |f| along x for
repeated roots. It compares finite differences at two scales for stability.
The result is cached until the equation, sweep, limits or fixed values
change. A warning appears if the 6,000-sample display budget is reached.
Close branches, isolated roots, discontinuities and very narrow folds
can be missed or misclassified. Zoom in to resample a smaller region.

`src/critical.jl` searches near adjacent stable and unstable samples and
inconclusive roots. Newton iterations solve f = fₓ = 0 at folds. At crossings
and pitchforks they solve fₚ = fₓ = 0 and check f separately, where p is the
swept parameter. Two finite-difference scales check the local derivatives.
A nonsingular indefinite Hessian and a resolved second or third state
derivative distinguish a crossing from a pitchfork. The search tries at
most 256 seeds per diagram. Sampling, scaling, degeneracy or nonsmooth
equations can lead to missed or misleading labels. The app does not infer
events at infinity from curves leaving the viewport.

`src/branches.jl` joins roots on neighboring grid edges into paths and
splits them at changes of stability. Ambiguous cells can leave gaps.
Moving the slice resamples one column without rebuilding the diagram.
Changing the plot style or arrow settings reuses existing trajectories.

Each scalar orbit follows the sign of f on the clicked parameter slice.
It stops at the view boundary or a small distance before the first detected
equilibrium (up to 1.5% of the vertical span). A start at a zero stays
stationary. **Estimated time** integrates dx/f along the latest segment
using midpoint quadrature with finer spacing near its endpoints. This
estimate can lose accuracy near singularities or very small velocities.
The spatial scan can miss closely spaced zeros. Zoom in to inspect them.

## Interface tests

After instantiating the corresponding app, exercise the native CPU renderer
and synthetic input without a window.

```sh
julia --project=apps/strata apps/strata/app.jl --headless --backend=cpu --frames=4
julia --project=apps/strata apps/strata/smoke.jl
```

For browser checks, start the web server as above. In a second terminal
with a Python virtual environment active, run the following commands.
Use the same `PORT` in both terminals if you changed it.

```sh
python -m pip install playwright
python -m playwright install chromium
python apps/genie/smoke.py
```
