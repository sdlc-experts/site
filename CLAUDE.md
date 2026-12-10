# sdlc-experts.com

Static site. No build step: edit the HTML and CSS directly.

## Hosting

- Served from AWS (account sdlc-experts, region eu-north-1): a private S3 bucket behind CloudFront, stack `sdlc-site`, defined in `infra/site.yml`. The DNS zone is Route 53, stack `sdlc-dns` (`infra/dns.yml`); the domain is registered at GoDaddy, whose nameservers point at Route 53.
- Every push to `main` publishes the repo through `.github/workflows/deploy.yml` (`infra/publish.sh`). The pipeline's role can only write this site's bucket and refresh this site's distribution.
- `/design/*` is the design system, forwarded to its own distribution (stack `sdlc-design`, in sdlc-experts/design). Lens (stack `sdlc-lens`) is separate. Never change another app's stack from here.
- Infrastructure changes are made by an admin running `bash infra/setup.sh` (AWS CloudShell in eu-north-1), never by the pipeline.
- `/page` redirects to `/page/`, `www` redirects to the bare domain, and a missing page shows `404.html` (the CloudFront function in `infra/site.yml`).

## Design

This site uses the shared SDLC Experts design system: https://sdlc-experts.github.io/design/ (repo `sdlc-experts/design`). The `sdlc-design` skill (installed through `.claude/settings.json`) holds the rules; read it before any visual change.

- Every page links, in this order, before any local CSS: the preconnect to `https://sdlc-experts.github.io`, the two font preloads, `v1/tokens.css`, `v1/components.css`, then `/site.css`. Fonts, the favicon and the logo come from the design system; there are no local copies.
- `/site.css` holds page layout only (home sections, coding-agent grids, document pages). Never put a hex color, `rgb()` or a font name in it, or in a `style=""` attribute: use `var(--ink)`, `var(--display)` and the other tokens. The Design check on every pull request fails on hardcoded colors and fonts; mark a real exception with a `design-ok` comment and say why.
- The home page is `<body class="landing">`; privacy, accessibility and thanks are `<body class="doc">`.
- Need a component or a value the design system doesn't have? Don't add it here. Open a pull request on `sdlc-experts/design` (additions only; never rename or remove anything in `v1/`, other sites rely on it), and use it here once it is merged. Until then a copy may live in `/site.css` under `/* TODO(design PR #<number>): remove after merge */`.
- After a visual change, screenshot the changed pages at 1280px and 390px, with and without `prefers-contrast: more`.
