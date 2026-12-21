# Waxprint design

The app is a native iPhone app with no server. It calls Discogs and Claude directly, with both keys in the iPhone Keychain. **Plain Swift code tracks which releases are still possible, and Claude only words the questions and reads messy answers.** That split keeps the app from ever reporting a guess as a match. The app targets iOS 27, which Nick's iPhone runs (27.2.1).

This design turns the [PRD](prd.md) into decisions the backlog can be built from. Each decision below is an ADR (architecture decision record): what we chose, why, what we rejected, and what it costs us.

## One app, three outside services, no backend

The app is SwiftUI with no third-party packages. It talks to three outside services, and nothing else:

| Part | Built with | Talks to |
| --- | --- | --- |
| Barcode scanner | VisionKit `DataScannerViewController` (EAN-13, UPC-A) | camera, on the phone |
| Voice in and out | Speech `SpeechAnalyzer` + `DictationTranscriber`, `AVSpeechSynthesizer` | microphone and speaker, on the phone |
| Discogs client | `URLSession`, a local request throttle, a disk cache of release details | `api.discogs.com` |
| Claude client | `URLSession` to the Messages API with structured outputs | `api.anthropic.com` |
| Narrowing engine | plain Swift, no network | nothing; tested with saved Discogs data |

Settings (default folder, Discogs username) live in `UserDefaults`. The Discogs token and the Anthropic API key live in the Keychain. The app installs through TestFlight as an internal build, so it skips App Store review. The minimum version is iOS 27. That covers everything the voice design needs, and iOS 27's audio helpers (`AnalyzerInputConverter`, `CaptureInputSequenceProvider`) feed the microphone into `SpeechAnalyzer` without hand-written audio conversion.

## ADR 1: Claude through an API key, on Haiku 5.5

**Decision.** The app calls the Claude Messages API with an API key from the Console organization linked to Nick's Max plan. It uses `claude-haiku-5-5` at low effort, with structured outputs (`output_config.format` with a JSON schema), so every reply parses into a Swift type.

**Why.** Anthropic doesn't allow apps to use a Claude.ai subscription login (PRD finding 1). Haiku is the fastest model, which matters for the 1-minute target. It's also cheap: about 6 calls per record at roughly 3,000 input and 300 output tokens each comes to about $0.003 per record. That's under a cent against $100 a month in credits. Sonnet 5.5 would cost about $0.05 per record and respond more slowly.

**Rejected.** Sonnet or Opus by default: slower, and the job is small. A proxy server to hide the key: only Nick uses the app, so the key never leaves his phone.

**Consequence.** The model is one constant in the code. If Haiku gets fewer than 19 of the 20 test records right, switching to `claude-sonnet-5-5` is a one-line change, and the cost still stays under $5 a month.

## ADR 2: A personal Discogs token, sent on every request

**Decision.** Nick pastes a personal access token into Settings once. Every request sends `Authorization: Discogs token=…` and a fixed `User-Agent` such as `VinylFinder/1.0`. On first launch the app calls `GET /oauth/identity` to learn his username.

**Why.** A personal token acts as Nick, which is all the app needs, including writes to his collection. It gets the same 60 requests a minute as OAuth.

**Rejected.** OAuth 1.0a: it needs a registered app, a callback URL, and a sign-in flow, and only pays off if other people use the app someday.

## ADR 3: Plain code owns the candidate list; Claude never removes a release on its own

**Decision.** The narrowing engine is plain Swift. It holds the candidate releases and, for each detail (country, label, catalog number, year, vinyl color, runout per side, pressing plant, printed by), works out how the candidates split. Claude gets that table and returns the next question as JSON: which detail, the wording, the answer type (`yes_no`, `choice`, `runout`, `free_text`), and the options. After Nick answers, Claude returns which candidate IDs the answer fits. The engine accepts only IDs that were already candidates, and it keeps a release whenever Claude isn't sure.

**Update: Claude reads Discogs notes only as a last resort.** The engine words its own questions from the details above. Claude is called once per set of releases, only when the engine has nothing left to ask, would end on "can't tell apart", has 50 or fewer releases left, and at least one of them has notes. Claude gets each release's notes and returns yes/no questions, each with the IDs that fit "yes" and the IDs that fit "no". The engine treats each question as one more detail: a release listed under neither keeps both answers, so Claude still can't remove a release on its own. Nick chose this to keep costs down; a call is about 2,000 tokens.

**Why.** The success criteria require that the app never claims a wrong single match. Code that tracks the list is easy to test and predictable. Claude is good at the fuzzy parts: wording a question so it's easy to answer while holding a record, and judging that "clear red" fits "Red Transparent".

**Rejected.** Letting Claude hold the whole conversation and name the release at the end: it's hard to test, and a confident wrong answer looks the same as a right one.

**Consequence.** The result screen shows exactly which answers kept the final release in, because the engine records every step. When the list stops shrinking, the engine stops and shows the side-by-side comparison instead of guessing.

## ADR 4: Ask cheap questions first, so Discogs' 60-a-minute limit holds

**Decision.** Candidates come from the cheapest source that works:

1. **Barcode:** `GET /database/search?barcode=…&type=release`. This usually returns a few releases.
2. **Catalog number:** `GET /database/search?catno=…&type=release&format=Vinyl`.
3. **Artist and title:** search for the master, then `GET /masters/{id}/versions?format=Vinyl&per_page=100`.

Search results and version lists already show country, label, catalog number, and year. The engine asks about those first. It loads full details (`GET /releases/{id}`, which has the runouts, companies, and color) only when at most 30 candidates are left, or when at most 50 are left and the search data has nothing left to ask. First pressings often leave 33 to 50 releases that look the same in search data, and only their runouts and credits tell them apart. A local throttle keeps the app under 50 requests per rolling minute, using the `X-Discogs-Ratelimit-Remaining` header. Release details are cached on disk, so a release is never loaded twice.

**Budget.** A record with a barcode needs about 15 requests in total, including adding it to the collection. A record without one needs up to about 71: one album search, up to 20 pages of versions, then details for at most 50 releases. That takes a little over a minute the first time, and details come from the cache after that. Folders and custom fields load once per launch.

**Rejected.** Loading details for every version of a master up front: popular albums have hundreds, which would take minutes at 60 a minute.

## ADR 5: Spoken runouts are matched against what the candidates can be

**Decision.** After the app speaks a question, it starts listening on its own. Nick doesn't have to tap anything with the record in his hands. The answer ends when he stops talking: when the transcriber's words stop changing for a short pause. The `SpeechDetector` module was meant to do this, but on Nick's iPhone it reported nothing at all. Recognition runs on the phone with `DictationTranscriber` in English. Before a runout question, the app fills its `contextualStrings` with the words in the remaining candidates' runouts, such as `UTOPIA` and `MS`, within Apple's limit of 100 phrases.

The answer is then matched in three steps:

1. **Normalize** both sides: uppercase, number words to digits ("four" → 4), letter names to letters ("bee" → B), and strip spaces and symbols such as ‡ and ♥.
2. **Score** each candidate by edit distance against every runout variant it lists for that side. A release can list several.
3. **Decide.** If one candidate clearly scores best, the answer goes through. If two are close, Claude gets the transcript and both runouts. If they're still close, the engine asks about the one character where they differ: "After the number, is it A2 or A4?"

**Why.** Recognizing a code from scratch is unreliable. Picking the closest of a few known codes is reliable, even from a garbled transcript.

**Rejected.** Speech recognition in the cloud (such as Whisper through an API): it adds a second API key and a network round trip. It also wouldn't help much, because the real fix is matching against known candidates. Runout photos: Nick says they barely show up.

**Consequence.** Big on-screen buttons and a text field stay available for every question, for noisy rooms.

## ADR 6: Adding to the collection is four requests, and the app checks for duplicates first

**Decision.** The app first calls `GET /users/{u}/collection/releases/{id}` to warn about duplicates. Then it calls `POST /users/{u}/collection/folders/{folder}/releases/{id}`, which returns the new copy's `instance_id`. Then one `POST …/instances/{instance_id}/fields/{field_id}` for each of media condition, sleeve condition, and notes. Field IDs and dropdown options come from `GET /users/{u}/collection/fields`, so Nick's own custom fields appear too. **Open in Discogs** opens `https://www.discogs.com/release/{id}`, which iOS hands to the Discogs app.

**Consequence.** If a field request fails after the add succeeds, the app shows a retry for that field only. It never adds the release a second time.

## The app is tested against saved Discogs data before it touches the real API

The narrowing engine and the runout matcher get unit tests against saved release data for Nick's 20 test records (10 with barcodes, 10 without). The data is downloaded once with his token and stored in the repo. These tests check the success criteria: the right release at least 19 times out of 20, never a wrong single match, and 5 questions or fewer on average. Claude's replies in these tests come from recorded responses, so the tests are fast and free. One test run also calls the live API to check that the prompts still work.

## Next step

The work is split into five slices in the [backlog](backlog.md).
