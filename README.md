# karsh.page

Personal site, built with React, Vite and Tailwind CSS 4.

## Building

```bash
npm ci
npm run build
```

The built site lands in `dist/`. Use `npm run dev` for a local server while
working on it.

Tailwind is configured in `src/index.css`; there is no separate Tailwind config
file.

`mise.toml` pins the Node and npm versions CI uses, Node 26 with npm 11.

## CI

Every pull request and every push to `main` runs three jobs in
`.github/workflows/ci.yml`: `lint` runs ESLint, `typecheck` runs `tsc`, since
the Vite build does not check types, and `build` runs the production build.

Pushes to `main` deploy to GitHub Pages through `workflow.yaml`, which runs the
same lint, type-check and build first and stops without deploying if any of
them fails. The branch rules do not yet require the `ci.yml` checks to pass
before merging, so a failing pull request can still be merged; it just never
reaches the site.

Both workflows only read the repository, apart from the deploy job's Pages
permissions, and never run a fork's code with secrets. Every action is pinned
to a commit and Node to an exact version; Renovate keeps the pins current.

## Terminal

`curl -sL karsh.page/terminal | sh` runs the site's shell version, which lives
in `public/terminal.d/`. See [its README](public/terminal.d/README.md).

## Dependency updates

Renovate keeps dependencies current and is set to group every update, majors
included, into a single pull request, opened before 6am on Sundays (Melbourne time). An
open pull request is not touched outside that window. Security fixes ignore the
schedule. See `renovate.json`.

Renovate updates lockfiles with npm 11, and holds the npm pin in `mise.toml`
below 12, because npm 12 refuses to install Tailwind 4's wasm engine package.
TypeScript is held below 7 until `typescript-eslint` supports it.
