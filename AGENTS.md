# Development conventions

- Work on a development branch. Submit a pull request against main.
- Develop with Juliaup release and maintain Julia 1.12 compatibility.
- Keep the root package independent of both graphical frameworks. Place frontend
  dependencies in the corresponding app project and keep its relative source
  mapping to the root package.
- Use four-space indentation and Julia's ! convention for mutating functions.
  Keep numerical data in model coordinates. Treat cached paths as read-only,
  with one cache per viewer. Test invalidation when adding numerical inputs.
- Run the numerical tests in README.md after core changes. Exercise each affected
  frontend in its own environment and report any checks that could not run.
- Keep generated manifests and local server files out of commits.
