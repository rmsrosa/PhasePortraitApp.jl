# PhasePortraitApp.jl

Explore the Van der Pol oscillator in a browser or a native Strata window.
Both applications use the same Julia engine.

```math
\dot{x} = y, \qquad \dot{y} = \lambda (1-x^2)y - x
```

## Getting started

Install [Juliaup](https://julialang.org/install/), then run these commands
from the repository root. Julia 1.12 is the intended minimum. Use the
current stable release for development.

```sh
juliaup add release
juliaup default release
julia --project=. -e 'using Pkg; Pkg.instantiate(); Pkg.test()'
```

Choose either frontend. Each environment resolves the core from this checkout.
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

## Using the portrait

- Click inside the plot to replace the starting point. The marker shows the
  initial condition. Set **Final time** to a finite, positive number to
  integrate from zero to that time (default 24). Incomplete or invalid edits
  keep the last valid time.
- Move λ from 0 to 5. At zero the trajectories are circles in equal units.
  At one, start near the origin and watch the orbit approach a limit cycle.
- Enter finite axis limits in increasing order with a finite span. Invalid or
  incomplete edits leave the last valid view in place. Equal units preserves
  the limits and centers the plot within the available space.
- If a trajectory overflows or exceeds the solver budget, the other layers
  remain available. Click a different point or change λ to retry.
- Toggle the trajectory, direction arrows and nullclines independently.
  The two nullclines mark where the respective velocity components vanish.

## Numerical design

`src/PhasePortraitApp.jl` defines the model, immutable view settings and a
bounded per-viewer cache. The OrdinaryDiffEqTsit5 solver integrates with
adaptive steps and samples the solution at evenly spaced times
including the endpoint. The target spacing is 0.02 time units, with at most
6,001 plotted points to keep long integrations responsive. The field
uses unit directions scaled to the viewport and skips equilibria. Contour.jl
extracts the zero levels of both velocity components on a 202 × 202 grid.
These curves are numerical approximations and may miss fine features.

Changing the initial point or final time invalidates only the trajectory. Axis changes
invalidate the sampled field and nullclines. Changing λ invalidates all
three. A hidden layer is computed only when requested again. Each frontend
handles its own screen coordinates, input events and drawing.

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
