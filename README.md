# Waxprint

Waxprint is a personal iPhone app that finds the exact Discogs release of a vinyl record. Scan the barcode, or start from the catalog number or artist and title, then answer a few short questions by voice or tap (runout codes, country, label, vinyl color). Once one release is left, open it in the Discogs app or add it to a collection folder with condition and notes.

## Documents

- [PRD](docs/prd.md): the problem, goals, scope, and research.
- [Design](docs/design.md): the architecture and its six ADRs.
- [Backlog](docs/backlog.md): the setup checklist, five build slices, and the 20 test records.

## Stack

- Native SwiftUI app, iOS 27 minimum, no third-party packages and no backend.
- Discogs API with a personal access token; Claude Messages API (`claude-haiku-5-5`) with an Anthropic API key. Both keys live in the iPhone Keychain.
- Installed on Nick's iPhone through TestFlight.
