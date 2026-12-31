# BananaBucks

## Cost rule: the app is free and must cost nothing to run

BananaBucks is a free app and must not cost money to maintain. Do not add anything with a running cost:

- no servers or backends we would have to host or pay for;
- no paid APIs, including AI model APIs, called from the app or on a schedule;
- no services with metered pricing.

Use free, on-device, or Apple-provided options instead: SwiftData, CloudKit (iCloud), Apple's on-device frameworks such as Translation, and free public APIs such as Wikipedia's. A one-off paid task, such as generating content once at build time, needs the owner's explicit approval each time.

<!-- lab-rules:start -->
## Useful AI Lab rules

This repository is part of the Useful AI Lab (usefulailab.org). The full rules are docs/lab-rules.md in github.com/dcreey/useful-ai-lab; read them before changing this repo. The ones never to break:

- No running cost: no paid servers, no paid or metered APIs (AI included).
- No tracking, ads or third-party scripts.
- No secrets in the repo, ever.
- Pin everything: actions by commit SHA, dependencies in a lock file, tools by version.
- Nothing personal in a URL or link.
- Show unknown as unknown (rule 37); keep code, comments and text concise (rule 39).
- Commit freely; push to main only when the owner says so (main is live).
<!-- lab-rules:end -->
