# Waxprint

Personal iPhone app that identifies the exact Discogs release of a vinyl record. Read `docs/prd.md`, `docs/design.md`, and `docs/backlog.md` before changing behavior; the design's ADRs are binding unless Nick changes them.

## Rules

- SwiftUI, iOS 27 minimum, no third-party packages, no server.
- The narrowing engine is plain Swift and owns the candidate list. Claude only words questions and interprets answers; it never removes a release on its own (ADR 3).
- Stay under 50 Discogs requests per rolling minute and cache release details on disk (ADR 4).
- Never commit or paste secrets. The Discogs token and Anthropic API key are Amp secrets (`DISCOGS_TOKEN`, `ANTHROPIC_API_KEY`) in development and live in the Keychain in the app.
- Tests run against saved Discogs data for the 20 test records in `docs/backlog.md`, with recorded Claude replies.

## Building

The orb is Linux and has no Xcode. Build, test, and archive on the Mac satellite (`mac_sidecar`, image `macos-27`). Ask Nick before registering a bundle ID or uploading a TestFlight build.

Run the tests with:

```sh
xcodebuild test -project Waxprint.xcodeproj -scheme Waxprint -destination 'platform=iOS Simulator,name=iPhone 17' CODE_SIGNING_ALLOWED=NO
```

Debug builds fall back to a `DISCOGS_TOKEN` environment variable when the Keychain has no token, so a simulator run can use the Amp secret: `SIMCTL_CHILD_DISCOGS_TOKEN=… xcrun simctl launch …`, or `TEST_RUNNER_DISCOGS_TOKEN=…` for `xcodebuild test`. The Mac mirror only copies tracked files, so the secret doesn't reach the Mac on its own. To pass it across, serve it once from the orb on a local port, forward that port with `mac_sidecar` (`forward_ports`), fetch it into `/tmp` on the Mac with `curl`, then stop the server.

The project uses folder-synced groups, so new files in `Waxprint/` and `WaxprintTests/` join their target without editing `project.pbxproj`.

## Docs

Keep `docs/backlog.md` current: tick items and update each slice's status line as work lands.
