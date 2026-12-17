# Waxprint PRD

**Status: brief and PRD agreed; ready for technical design.** The plan holds up. Discogs has every detail needed to tell pressings apart, and the app can add a record to a chosen folder with condition and notes. Claude runs through an API key paid for by the $100 a month in API credits that comes with Nick's Max plan. **Voice is in the MVP**, because Nick reads runouts out loud while holding the record.

This page has three parts: the problem brief, the PRD, and the research both rest on. Next comes the [technical design](design.md).

## Problem brief

**Who.** Nick, a vinyl buyer who logs every record in his Discogs collection and wants the exact release (the specific pressing), not just the album.

**What hurts.** A popular album can have hundreds of releases on Discogs. To pick the right one, Nick checks the barcode, the matrix/runout codes on each side, the labels, the "printed by" and "pressed by" credits, the country of pressing, the cover details, and the vinyl color. He then compares all of it against release after release. That takes 2 to 5 minutes per record, with the record in one hand and the phone in the other. About half his records have no barcode, which makes the search slower.

**What we're building.** An iPhone app that starts from a barcode scan, or from the catalog number or artist and title when there's no barcode. It then asks short questions that Nick answers by voice or with a tap, such as "Read me the side A runout" or "What color is the vinyl?". Each answer removes the releases that don't match, until one is left. Nick then opens that release in the Discogs app or adds it to a folder with condition and notes.

**Success criteria:**

- Identifying a record takes **under 1 minute** on average, down from 2 to 5 minutes today.
- Nick can answer every question **without putting the record down**.
- In a test on 20 records Nick has already identified by hand (10 with a barcode, 10 without), the app finds the same release **at least 19 times** and never claims a single match that turns out wrong.
- The app usually needs **5 questions or fewer**, with or without a barcode.
- When the app can't narrow it down to one, it says so, shows what's left, and lists the details that still differ. It never adds a release that's only a guess.
- Adding to a folder with condition and notes takes **under 15 seconds** after the match.

## PRD

### Goals

1. Narrow down to the exact Discogs release from a barcode scan, or from a catalog number or artist and title, plus a few guided questions.
2. Ask the question that removes the most remaining candidates, phrased so it's easy to answer while holding the record.
3. Let Nick answer by voice, including reading runout codes out loud.
4. Show why a release matched: which answers confirmed it.
5. Open the match in the Discogs app, or add it to a chosen folder with media condition, sleeve condition, and notes.

### Non-goals (for the MVP)

- Publishing on the App Store or supporting other users. This is Nick's personal app, installed through TestFlight.
- Judging condition or value for Nick, or anything to do with the marketplace.
- Editing or submitting data to the Discogs database.
- Reading runouts or labels from photos. Runouts barely show up in a photo, so voice replaces this.
- Working offline.

### User stories

1. As Nick, I scan the barcode on the sleeve and immediately see how many candidate releases match.
2. As Nick, when there's no barcode, I say or type the catalog number from the spine or label, or the artist and title, and the app finds the candidates.
3. As Nick, I hear or read one question at a time and answer by voice ("yes", "red", "P B 4 1 4 4 7 A 2") or with a tap.
4. As Nick, when I read a runout out loud imperfectly, the app still matches it to the right candidate, and asks me to confirm when it isn't sure.
5. As Nick, I can say "I can't tell" or "skip", and the app moves on to another distinguishing detail.
6. As Nick, once one release is left, I see its cover, title, year, country, and the details I confirmed, and I can open it in the Discogs app.
7. As Nick, I add the match to a folder (the app remembers my last folder) and set media condition, sleeve condition, and notes, by voice or with a tap. The app warns me if it's already in my collection.
8. As Nick, when two or more releases remain, I see them side by side with their differences highlighted and pick one myself.

### MVP scope

| In the MVP | Later |
| --- | --- |
| Barcode scanning with the camera | History of past identifications |
| Starting from catalog number or artist and title | Batch mode for a stack of new records |
| Guided questions that cut down the candidates, with Claude choosing and phrasing them |  |
| Voice answers, including runout codes; the app can read questions aloud |  |
| Result screen showing the evidence |  |
| Opening the release in the Discogs app |  |
| Adding to a chosen folder with media condition, sleeve condition, and notes, with a duplicate warning |  |
| Settings for the Discogs token, the Anthropic API key, and the default folder |  |

### How it narrows things down (product view)

1. **Find candidates.** With a barcode, search Discogs by barcode; that usually returns a few releases. Without one, search by catalog number, or by artist and title to find the album's "master" (Discogs' group of all versions of an album). The master's version list already shows country, label, catalog number, format, and year, so the app filters to vinyl and asks about country or label before loading anything else.
2. **Load details** for each remaining candidate: runout codes, pressing plant, other companies, vinyl color, format notes, and label/catalog number.
3. **Ask questions.** Claude looks at what still differs between the candidates and picks the most useful next question. Plain code can compare most answers. Claude chooses and words the question, and matches messy spoken answers against the runouts the candidates actually have.
4. **Stop** when one release is left, or when nothing left to ask separates the rest, then show the result.

**Why voice works for runouts.** Speech recognition alone garbles codes like "PB 41447 A2 UTOPIA MS". But the app already knows the few runouts the remaining candidates can have. It only has to decide which of those Nick read, not write down a code from scratch, so close enough is good enough. When two candidates differ by a single character, the app asks about that character ("Is there an A2 or an A4 after the number?").

### Decisions

- **The app is called Waxprint**, after the idea of a record's fingerprint. No App Store app uses the name yet; App Store Connect confirms it when the app record is created.
- **The app speaks and listens in English**, including codes read letter by letter.
- **The speed target is under 1 minute** on average per record.

### Setup to do before building

- **Claim the API credits.** On claude.ai, go to Settings > Billing > API credits, link a Claude Console organization, then create an API key there. The $100 arrives each month and doesn't roll over.
- **Create a Discogs personal access token** in Discogs settings under Developers.

## Research findings

| # | Question | Finding | What it means for us |
| --- | --- | --- | --- |
| 1 | Can the app use Nick's Claude.ai subscription? | **No.** Anthropic doesn't let other developers "offer Claude.ai login into their own applications, or route requests through Free, Pro, Max, or Ultra plan credentials", and doesn't let them store subscription tokens ([Claude Code legal page](https://code.claude.com/docs/en/legal-and-compliance)). Apps should use an API key ([help center](https://support.claude.com/en/articles/13189465)). Max plans (5x and 20x) include **$100 a month in API credits** for one linked Claude Console organization; they cover the Claude API and expire each billing cycle ([help center](https://support.claude.com/en/articles/17154008)). | Use an API key from that Console organization, kept in the iPhone's Keychain. At cents per record, $100 a month covers far more records than Nick buys. |
| 2 | Discogs login: personal token or OAuth app? | Every request must be authenticated. A **personal access token** acts as its owner only. **OAuth 1.0a** (registering an app with a consumer key and secret) is for acting on behalf of other users. Both get the same rate limit ([API docs](https://www.discogs.com/developers)). | Use a personal token, pasted into the app once. OAuth only matters if other people use the app someday. |
| 3 | Does the API include the identifiers we need? | **Yes.** A release has `identifiers` (Barcode, Matrix / Runout with notes like "A side runout, variant 1", Label Code, Pressing Plant ID, Rights Society, and more), `companies` with roles (Pressed By, Printed By, Lacquer Cut At, Mastered At, and more), `formats` with descriptions and free text where the vinyl color usually appears (for example "Red Transparent"), plus `labels` with catalog numbers, `country`, `notes`, and images. Search filters by `barcode`, `catno`, `label`, `country`, `year`, and `format`. A master's versions can be filtered by format, label, year, and country. | Every detail Nick checks by hand is available. Runout and color are free text entered by Discogs users, so matching has to tolerate differences in spelling and spacing. That's where Claude helps. |
| 4 | Rate limits | **60 requests per minute** per user, measured over a rolling 60-second window. The response headers show how many requests are left. | Search and version lists don't include runout codes, so each candidate needs its own detail request. Filter on what the lists already show (format, country, label, catalog number, year) and on early answers, then load details for at most ~30 candidates. Cache what's been loaded. This matters most for the half of records without a barcode. |
| 5 | Adding to a folder, with condition and notes | `POST /users/{username}/collection/folders/{folder_id}/releases/{release_id}` adds the release and returns its instance (one copy in the collection). A second call per field sets that copy's notes fields: by default Media and Sleeve (dropdowns with the standard grades, such as "Very Good Plus (VG+)") and Notes (free text). The API can list and fill Nick's custom fields but can't create them. Folder 1 is "Uncategorized", and folder 0 ("All") can't receive releases. Other endpoints list folders and show whether a release is already in the collection. | All possible with the personal token: about 4 requests per record. The app reads Nick's field list, so custom fields he made on the website show up too. |
| 6 | Opening the release in the Discogs iOS app | Discogs' iOS app claims `discogs.com/release/*` and `/master/*` as universal links (in its [apple-app-site-association file](https://www.discogs.com/.well-known/apple-app-site-association)). | Open `https://www.discogs.com/release/{id}`. iOS opens it in the Discogs app when it's installed and in Safari when it isn't. |
| 7 | Barcode scanning and voice | iOS has a built-in camera barcode scanner that runs on the phone (VisionKit). iOS speech recognition and text-to-speech also run on the phone and are free. | Scanning and voice are both cheap to build. The hard part of voice, getting runout codes right, is solved by matching against the candidates' known runouts (see "Why voice works for runouts"). |
| 8 | Installing on Nick's iPhone | Nick has an Apple Developer account. | Install through TestFlight; no App Store review for internal testers. |

## Next step

The technical design and its ADRs are in [design.md](design.md). Then the [backlog](backlog.md).
