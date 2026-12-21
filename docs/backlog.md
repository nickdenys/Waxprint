# Waxprint backlog

The app gets built in five slices. Each one ends with something Nick can use on his iPhone through TestFlight, and each has a test with real records that decides when it's done. **Every slice is measured against the 20 test records below, picked from Nick's own Discogs collection.** Nick confirmed that each entry is the exact pressing he owns.

The order follows the [design](design.md). The barcode path comes first because it's the simplest whole flow. Voice comes after taps work, so voice bugs and narrowing bugs never show up at the same time. Starting without a barcode comes last, because it reuses everything before it and adds the most Discogs requests. The targets come from the [PRD](prd.md).

## Setup comes before slice 1

Status: Todo

Nick's part:

- [x] Claim the Max API credits (claude.ai → Settings → Billing → API credits), link a Console organization, and create an API key
- [x] Create a Discogs personal access token (Discogs settings → Developers)
- [x] Pick 20 test records, 10 with a barcode and 10 without (picked from the collection; see the table below)
- [x] Confirm each test record's collection entry is the exact pressing you own, and that you have all 20 at hand
- [x] Add the app as "Waxprint" at App Store Connect → Apps → New App, once its bundle ID is registered

Build side:

- [x] Create the Xcode project `Waxprint` (SwiftUI, iOS 27, no third-party packages) and register the bundle ID (`com.nickdenys.waxprint`, team 92899GKCYJ)
- [x] Upload a first build to TestFlight and install it on Nick's iPhone (0.1 build 1, internal group "Nick")
- [x] Write a script that downloads the 20 test releases (and their masters' version lists) from Discogs into the repo, for the tests

## The test records are the hardest albums in Nick's collection

All 20 come from albums with 100 to 778 vinyl versions on Discogs, which is where picking the exact pressing takes longest. The barcoded ones cover new reissues, colored vinyl, and pressings from Russia and Japan. Some barcodes match up to 12 releases. The ones without a barcode are 1960s to 1980s pressings from the UK, US, the Netherlands, Germany, and Japan, which is where runout codes and pressing plants decide the answer.

| # | Record | Release | Vinyl versions | Why it's a good test |
| --- | --- | --- | --- | --- |
| 1 | The Beatles – Sgt. Pepper's (2021) | [22397635](https://www.discogs.com/release/22397635) | 778 | Barcode matches 12 releases |
| 2 | The Beatles – Abbey Road (2019) | [14186441](https://www.discogs.com/release/14186441) | 614 | Barcode matches 7 releases |
| 3 | The Beatles – The Beatles (2018) | [12770560](https://www.discogs.com/release/12770560) | 607 | Barcode matches 2; 20 runout entries |
| 4 | Pink Floyd – Wish You Were Here (2016) | [25885156](https://www.discogs.com/release/25885156) | 493 | Barcode matches 10; 42 runout entries |
| 5 | Black Sabbath – Paranoid (2024) | [30448664](https://www.discogs.com/release/30448664) | 320 | Red with black splatter; barcode matches 1 |
| 6 | The Rolling Stones – Beggars Banquet (2023) | [26830400](https://www.discogs.com/release/26830400) | 294 | Multicolored vinyl; barcode matches 2 |
| 7 | The Doors – Strange Days (2012) | [3738125](https://www.discogs.com/release/3738125) | 206 | Barcode matches 2 |
| 8 | John Coltrane – A Love Supreme (2017) | [10136969](https://www.discogs.com/release/10136969) | 178 | Russian pressing; barcode matches 1 |
| 9 | John Williams – Star Wars (2026) | [35764129](https://www.discogs.com/release/35764129) | 100 | Japanese, blue translucent; barcode matches 2 |
| 10 | David Bowie – Station To Station (2021) | [17031126](https://www.discogs.com/release/17031126) | 100 | White vinyl; barcode matches 2 |
| 11 | The Beatles – A Hard Day's Night (UK 1964) | [649306](https://www.discogs.com/release/649306) | 597 | No barcode; 34 runout entries |
| 12 | The Beatles – Revolver (NL 1966) | [16062221](https://www.discogs.com/release/16062221) | 587 | No barcode; Dutch pressing, no plant listed |
| 13 | The Beatles – Help! (UK 1965) | [9131502](https://www.discogs.com/release/9131502) | 486 | No barcode; only 2 runout entries |
| 14 | The Beatles – Magical Mystery Tour (US 1967) | [3352599](https://www.discogs.com/release/3352599) | 337 | No barcode; Scranton plant; 38 runout entries |
| 15 | The Rolling Stones – Let It Bleed (US 1969) | [4730551](https://www.discogs.com/release/4730551) | 311 | No barcode; Shelley plant |
| 16 | Carole King – Tapestry (DE 1971) | [387851](https://www.discogs.com/release/387851) | 276 | No barcode; German pressing |
| 17 | David Bowie – Ziggy Stardust (UK 1980) | [5377358](https://www.discogs.com/release/5377358) | 244 | No barcode; UK reissue |
| 18 | Dire Straits – Making Movies (NL 1980) | [945645](https://www.discogs.com/release/945645) | 168 | No barcode; 26 runout entries |
| 19 | Eric Clapton – 461 Ocean Boulevard (JP 1980) | [5749729](https://www.discogs.com/release/5749729) | 173 | No barcode; Japanese pressing |
| 20 | Rush – 2112 (US 1976) | [13580485](https://www.discogs.com/release/13580485) | 139 | No barcode; Terre Haute plant |

## Slice 1: Scan a barcode and see the matching releases

Status: Done. On Nick's iPhone (TestFlight build 1), scanning the 10 barcoded test records works, and the app uses the token from Settings.

- [x] Settings screen for the Discogs token and Anthropic API key, stored in the Keychain
- [x] Discogs client: the token header, a fixed `User-Agent`, and the throttle that stays under 50 requests a minute, also when requests overlap
- [x] Look up the username with `GET /oauth/identity` on launch and save it
- [x] Barcode scanner (VisionKit, EAN-13 and UPC-A)
- [x] Search by barcode, limited to vinyl releases
- [x] Candidate list: cover thumbnail, title, country, year, label and catalog number, format
- [x] Tapping a candidate opens it in the Discogs app

**Done when** scanning each of the 10 barcoded test records shows a list that contains the correct release.

## Slice 2: Narrow down to one release with taps

Status: Doing. The engine and screens word their own questions. Claude is called only when narrowing would otherwise end on "can't tell apart" and some of the releases left have Discogs notes: it reads the notes and returns yes/no questions with which releases each answer fits, and the engine asks them like any other (Nick's choice, to keep costs down). On the saved data, all 10 barcoded records now end on the right release, never on a wrong single match. Only Wish You Were Here (25885156) needs Claude: it differs from 9180570 only in its notes ("Is the catalog number printed low on the right side of the inner sleeve?"). That reply cost about 1,900 tokens on Haiku. The app needs the Anthropic API key in Settings for this; without it, narrowing ends on the comparison as before. TestFlight build 12 (0.1) has it, in the internal group "Nick"; untested on his iPhone.

- [x] Narrowing engine: the candidate list, how each detail splits it, and the record of which answers kept each release
- [x] Load full release details once 30 or fewer candidates are left, cached on disk
- [x] Script that saves the barcode searches and release details for the 10 barcoded test records (`scripts/fetch-testdata.sh`)
- [ ] Claude client using structured outputs: next question, and which candidates an answer fits (done for questions from Discogs notes; the engine still words the other questions)
- [ ] Question screen: big answer buttons, a text field, and "I can't tell" / "skip" (buttons and "I can't tell" are done; the text field needs Claude)
- [x] Result screen with the evidence, plus the side-by-side comparison when the list stops shrinking
- [x] Go back to the previous question, from the question, match, or comparison screen, keeping details already loaded
- [x] Unit tests for the engine on the saved test data, with recorded Claude replies (`scripts/record-claude.sh` records any missing reply)

**Done when** all 10 barcoded test records end on the correct release, none ends on a wrong single release, and the app needs 5 questions or fewer on average.

## Slice 3: Answer by voice

Status: Doing. Everything except Claude's part is built, but voice doesn't work yet on Nick's iPhone: in his first try the app heard nothing, even though it has microphone access. Every listening failure used to show "No microphone", so the question screen now names the step that failed and the system's reason, listening follows Apple's sample setup, and "Listening" shows only once the microphone is open. In build 6, the catalog number mic on Start failed about 3 s after Nick stopped talking, with only "Couldn't listen right now": the analyzer stopped on its own and only a cancellation reached the screen. Listening now reports the error that stopped it, and an empty result on Start or in Add to collection now says nothing was heard instead of failing silently. Settings shows a Voice log of the last 5 listens from every mic (which screen, model, audio route, microphone level each second, speech detected, each result, interruptions, errors) to copy. Every mic now shows the words as Nick talks: the catalog number and runout fields fill in, a question shows them in its Listening caption, and Add to collection shows a Hearing caption. TestFlight build 7 (0.1) has all of this, in the internal group "Nick". On build 7 the question screen showed the real failure: "Audio input timestamp overlaps or precedes prior audio input". The capture provider's timestamps overlap on the iPhone, so listening now passes audio to the analyzer without them, and the log counts the overlaps. Nick's build 7 voice log showed recognition working on Start ("46912264", "123") with healthy microphone levels, but two more bugs: SpeechDetector never reported anything, so listening only ended after 8 s or a tap, and finishing the analyzer ended the results with a cancellation, which threw away the words already heard. The answer now ends when the words stop changing for the pause, without SpeechDetector, and a cancelled result stream keeps its words. On build 8 the catalog number worked end to end, but a question crashed the app as listening started: AnalyzerInput.buffer, used to drop the overlapping timestamps, traps on some inputs. Listening now feeds the microphone through AVAudioEngine and AnalyzerInputConverter, which gives input without timestamps, and keeps the audio session the question was spoken in. On build 9 voice answers questions on Nick's iPhone: "No", "No" and "Yes" were heard and applied, with no crash. Two follow-ups are fixed since: finishing recognition once never returned after "No", so it now gets 2 s before the words so far are used, and the spoken question read "SES 123”" as "SES 123 inches", so quote marks are no longer spoken. TestFlight build 10 (0.1) has these, in the internal group "Nick". After build 10, a question answers as soon as the live words name one option clearly ("United States"), and closes the microphone, except on runout questions and while the words could still become "not sure" or a longer option. The voice says "record", "Live", "side A", "Ltd", "Mfg", "180g" and "℗" the right way, and reads numbers in codes one digit at a time (quoted Discogs values such as "SES 123", numbers joined to letters such as "SLS-123", and any of 5 digits or more), while "180g", "12-inch", "45 RPM", decades and years stay whole. TestFlight build 13 (0.1) has this, in the internal group "Nick", and an X on the question screen goes back to Start. TestFlight build 11 (0.1) has these, in the internal group "Nick". On build 11 Nick confirmed answers land as soon as he names one. The simulator has no microphone or speech model, so listening needs Nick's iPhone. On the saved data, 198 simulated readings that differ from Discogs' text (started elsewhere on the circle, misheard, or both) never lost the true release, and 142 removed at least one other release. A runout question also takes a typed runout. Claude's help for close runouts waits for the Anthropic API key.

- [x] Speak each question aloud
- [x] Listen automatically after the question, in English, and stop when Nick stops talking (works on Nick's iPhone from build 9: waits 8 s for him to start, ends once his words stop changing for 1.5 s, or 3 s on runout questions)
- [x] Prime recognition with the words in the remaining candidates' runouts
- [ ] Runout matcher: normalize the transcript, score it against each candidate's runouts, ask Claude when two are close (done except asking Claude; a reading within one character of two releases keeps both)
- [ ] Ask about the single differing character when the matcher still can't decide (not built: the engine asks yes/no about whole runout words, such as "21", not single characters)
- [ ] Unit tests for the matcher with real transcripts Nick records while reading the test runouts (tests use simulated transcripts so far)

**Done when** Nick identifies the 10 barcoded test records without touching the phone after the scan, in under 1 minute on average.

## Slice 4: Add the record to the collection

Status: Done, except the timing. On Nick's iPhone, 3 test records went into the chosen folder with the right condition and notes, so Discogs accepts the field values. The 15-second target wasn't timed. Saying a condition is untested, since Nick tested without voice.

- [x] Load folders and custom fields once per launch
- [x] Duplicate warning when the release is already in the collection
- [x] Add to the chosen folder, then set media condition, sleeve condition, and notes (tested against a stub)
- [x] Retry a single failed field without adding the release twice (also when an add went through but its reply was lost, or Nick left and came back; the copy keeps the folder it actually went to)
- [x] Remember the last folder; accept condition by voice ("very good plus") (voice untested on a device)

**Done when** 3 test records show up in the Discogs app in the right folder with the right condition and notes, each added in under 15 seconds after the match.

## Slice 5: Start without a barcode

Status: Doing. Everything is built and works against live Discogs data in the simulator, but the done test isn't met. On the saved data, 4 of the 10 records without a barcode end on the right release, from either starting point, after about 8 questions on average. None ends on a wrong release, and Nick's release is never removed. The other six end side by side with 2 to 63 releases that Discogs' data can't tell apart:

- Duplicate entries for one pressing, where one lists a subset of the other's runouts: A Hard Day's Night (649306, 3 left), Let It Bleed (4730551, 2 left), and 2112 (13580485, 3 left once details load).
- Pressings that differ only in notes and free-text format details, such as tax codes on the sleeve: Help! (9131502, 33 left), Tapestry (387851, 4 left), and Making Movies (945645, 5 left).

Claude reading the notes, as for Wish You Were Here in slice 2, can't fix the second kind: none of these releases has notes in the saved data, so the differences live only in free-text format details. Typing a catalog number works on Nick's iPhone; saying it is untested.

The decade question is the main splitter in search data, but it's also the riskiest. A repress often prints only the album's original ℗ year, and a wrong decade removes Nick's release. The question tells him not to go by the ℗ year and to skip when unsure. The tests always answer with the release's Discogs year, so they can't catch this mistake.

Details load once 30 or fewer releases are left, and also for up to 50 when search data has nothing left to ask (ADR 4, updated with Nick's OK). Without that, 6 of the 10 stall at 33 to 63 near-identical first pressings. 2112 stays at 63, above that limit. The worst case is about 71 requests, a little over a minute the first time. The engine now also asks "Read me the side A runout" when that splits the releases better than any yes/no question, and asks who printed the sleeve.

- [x] Start from a catalog number, spoken or typed (keeps only exact catalog number matches when there are any; spoken untested on a device)
- [x] Start from artist and title: find the master and list its vinyl versions (LP masters listed first, since singles and EPs share the name)
- [x] Ask about country, label, catalog number, and year before loading any full details (year is asked as a decade)
- [x] Engine tests on the 10 no-barcode test records, from both starting points

**Done when** the full 20-record test passes: at least 19 correct, no wrong single match, 5 questions or fewer on average, and under 1 minute on average.

## Groove redesign

Status: Doing. Every screen is rebuilt in the Groove design from Claude Design's handoff, and simulator screenshots match each board in dark and light. All tests pass. TestFlight build 5 (0.1) has it, with the Settings button and the review findings fixed,, in the internal group "Nick". Voice timing, haptics, VoiceOver, and the Liquid Glass dock are untested on a device until Nick tries it.

- [x] Colours, type, spacing, and shapes from the design tokens, in dark and light
- [x] Shared parts: glass dock, count hero, groove disc, edge glow, live caption, answer tiles, grade ruler, fact grid, answer funnel, cover art, buttons
- [x] Question screen with every voice phase, the country grid, and the runout reading
- [x] Match, Can't tell apart (2 releases side by side, 3 or more as stacked cards), and Add to collection as a sheet
- [x] Start with a search mode switch, scanner with torch and "Type the barcode", album picker with "Edit search", matching releases, loading, and Settings
- [x] The engine reports how many releases each answer keeps, tested on the 20 records
- [x] Dynamic Type through AX5: answers and Start's search panel scroll with the screen, and two-button docks stack
- [x] Increase Contrast edges and Reduce Motion fallbacks (contrast checked in the simulator; Reduce Motion by code only)
- [x] Nick picks how Can't tell apart looks with 3 or more releases (stacked cards, Nick's OK)
- [x] Upload to TestFlight (build 3; build 4 fixes the Settings button on Start; build 5 fixes what a code review found)
- [ ] Try it on Nick's iPhone, including VoiceOver and voice

**Done when** Nick has used the redesign on his iPhone for a few records and is happy with it.
