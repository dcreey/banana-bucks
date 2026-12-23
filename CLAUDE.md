# BananaBucks

## Cost rule: the app is free and must cost nothing to run

BananaBucks is a free app and must not cost money to maintain. Do not add anything with a running cost:

- no servers or backends we would have to host or pay for;
- no paid APIs, including AI model APIs, called from the app or on a schedule;
- no services with metered pricing.

Use free, on-device, or Apple-provided options instead: SwiftData, CloudKit (iCloud), Apple's on-device frameworks such as Translation, and free public APIs such as Wikipedia's. A one-off paid task, such as generating content once at build time, needs the owner's explicit approval each time.

<!-- lab-rules:start -->
## Useful AI Lab rules

This repository is part of the Useful AI Lab (usefulailab.org). The full rules, and the script that checks them, are in the lab's site repo: `docs/lab-rules.md` and `tools/audit-repos.js` in github.com/dcreey/useful-ai-lab. In short:

- No running cost: no paid servers or paid/metered APIs, AI included. No tracking, ads or third-party scripts.
- No secrets in the repo, ever. No private tooling blocks (such as `rtk-instructions`) in committed files.
- Pin everything: actions by commit SHA with the version as a comment, containers by digest, dependencies in a lock file or `==`, tools a workflow installs by version, downloaded binaries by sha256.
- Workflows: top-level `permissions:`, `persist-credentials: false` on checkout, values reach `run:` scripts through `env:`. Keep the Security workflow, CI and Dependabot green.
- Every search, filter, selection and other user action is kept in the URL's query parameters (a site's pages, and an app's web pages and deep links), so reload, back/forward and shared links restore it. Never anything personal (income, usage, copays, names, addresses, health details).
- Where it makes sense, every search result, record or page view has a "Copy for AI" button and Ask Claude / ChatGPT / Grok / Perplexity links, so a person can take what's on screen to their own AI. The site sends nothing itself; personal inputs only by the person's choice, never in a link.
- Every site keeps `sitemap.xml`, `llms.txt` and `robots.txt` current and consistent with the other lab sites, and updates them in the same change as its pages, data files or description. robots.txt allows everyone, AI crawlers included.
- Commit freely; push to main only when the owner says so (main is live).
<!-- lab-rules:end -->
