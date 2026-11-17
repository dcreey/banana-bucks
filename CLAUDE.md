# BananaBucks

## Cost rule: the app is free and must cost nothing to run

BananaBucks is a free app and must not cost money to maintain. Do not add anything with a running cost:

- no servers or backends we would have to host or pay for;
- no paid APIs, including AI model APIs, called from the app or on a schedule;
- no services with metered pricing.

Use free, on-device, or Apple-provided options instead: SwiftData, CloudKit (iCloud), Apple's on-device frameworks such as Translation, and free public APIs such as Wikipedia's. A one-off paid task, such as generating content once at build time, needs the owner's explicit approval each time.
