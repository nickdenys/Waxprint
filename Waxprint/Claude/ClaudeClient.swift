import Foundation

nonisolated enum ClaudeError: LocalizedError {
    case http(Int, String)
    case noAnswer(String)

    var errorDescription: String? {
        switch self {
        case .http(let status, let message): "Claude returned \(status): \(message)"
        case .noAnswer(let reason): "Claude gave no answer (\(reason))."
        }
    }
}

/// Calls Claude through the Messages API with structured outputs (ADR 1).
/// Its one job is comparing Discogs' notes once nothing else tells the
/// releases left apart; the engine still decides what to remove (ADR 3).
nonisolated struct ClaudeClient: Sendable {
    let apiKey: String

    static let model = "claude-haiku-5-5"
    /// Notes longer than this are cut, to keep a 30-release call cheap.
    static let notesLimit = 1500

    /// Yes/no questions from the notes that split `candidates`; empty when
    /// the notes don't tell them apart.
    func noteQuestions(_ candidates: [Candidate]) async throws -> [NarrowingEngine.NoteQuestion] {
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = Self.notesRequest(candidates)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            struct Failure: Decodable { struct Detail: Decodable { let message: String }; let error: Detail }
            let message = (try? JSONDecoder().decode(Failure.self, from: data))?.error.message ?? String(decoding: data.prefix(200), as: UTF8.self)
            throw ClaudeError.http(status, message)
        }
        return try Self.noteQuestions(from: data, candidates: candidates)
    }

    // MARK: Request and reply, also used by the tests with recorded replies

    static let notesInstructions = """
    Nick is holding one vinyl copy and wants to know which Discogs release it is. It is one of the releases below. They match on every structured field Discogs has, so only their notes and format text can tell them apart.

    Find differences Nick can check on his copy by looking at the labels, sleeve, inner sleeve, inserts, stickers, or runout, and turn each into a yes/no question. Return up to 3 questions, the most useful first:
    - question: one short sentence read aloud to someone holding the record, saying where to look, such as "Is the catalog number printed on the inner sleeve?"
    - name: 2 to 5 words for a list of evidence, such as "Cat# on inner sleeve".
    - yes: IDs of the releases whose notes or format text say the answer is yes.
    - no: IDs of the releases whose notes or format text say the answer is no.

    A release in the wrong list is removed and could be Nick's record, so list a release only when its own text settles the answer, directly or by comparison with a release it names ("Almost identical to [r=123] but without the sticker"). Leave a release out of both lists when its text says nothing about it. Each question needs at least one release in each list. Skip differences that can't be seen on a copy, such as release dates, quantities pressed, or Discogs editing history. Return an empty list when nothing in the text tells the releases apart.
    """

    private static var schema: [String: Any] { [
        "type": "object",
        "properties": [
            "questions": [
                "type": "array",
                "items": [
                    "type": "object",
                    "properties": [
                        "question": ["type": "string"],
                        "name": ["type": "string"],
                        "yes": ["type": "array", "items": ["type": "integer"]],
                        "no": ["type": "array", "items": ["type": "integer"]],
                    ],
                    "required": ["question", "name", "yes", "no"],
                    "additionalProperties": false,
                ],
            ],
        ],
        "required": ["questions"],
        "additionalProperties": false,
    ] }

    /// The request body, the same bytes for the same releases, so recorded
    /// replies in the tests are keyed by it.
    static func notesRequest(_ candidates: [Candidate]) -> Data {
        let releases = candidates.sorted { $0.id < $1.id }.map(describe).joined(separator: "\n\n")
        let body: [String: Any] = [
            "model": model,
            "max_tokens": 2000,
            "output_config": [
                "effort": "low",
                "format": ["type": "json_schema", "schema": schema],
            ],
            "system": notesInstructions,
            "messages": [["role": "user", "content": releases]],
        ]
        return try! JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
    }

    private static func describe(_ candidate: Candidate) -> String {
        let release = candidate.release
        var lines = ["Release \(candidate.id): \(release?.title ?? candidate.summary.title)"]
        let year = release?.year.map(String.init) ?? candidate.summary.year ?? "?"
        lines.append("Country: \(release?.country ?? candidate.summary.country ?? "?"), year: \(year)")
        let labels = (release?.labels ?? []).map { "\($0.name) \($0.catno ?? "")".trimmingCharacters(in: .whitespaces) }
        if !labels.isEmpty { lines.append("Labels: \(labels.joined(separator: "; "))") }
        let formats = (release?.formats ?? []).map { format in
            ([format.name] + (format.descriptions ?? []) + [format.text].compactMap { $0 }).joined(separator: ", ")
        }
        if !formats.isEmpty { lines.append("Format: \(formats.joined(separator: "; "))") }
        let notes = (release?.notes ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        lines.append("Notes: \(notes.isEmpty ? "none" : String(notes.prefix(notesLimit)))")
        return lines.joined(separator: "\n")
    }

    /// Reads a Messages API reply. IDs that aren't among `candidates` are
    /// dropped, and so is a question left without a yes and a no.
    static func noteQuestions(from data: Data, candidates: [Candidate]) throws -> [NarrowingEngine.NoteQuestion] {
        struct Reply: Decodable {
            struct Block: Decodable { let type: String; let text: String? }
            let content: [Block]
            let stop_reason: String?
        }
        struct Questions: Decodable {
            struct Question: Decodable { let question: String; let name: String; let yes: [Int]; let no: [Int] }
            let questions: [Question]
        }
        let reply = try JSONDecoder().decode(Reply.self, from: data)
        guard let text = reply.content.first(where: { $0.type == "text" })?.text,
              reply.stop_reason == "end_turn" else {
            throw ClaudeError.noAnswer(reply.stop_reason ?? "no text")
        }
        let ids = Set(candidates.map(\.id))
        return try JSONDecoder().decode(Questions.self, from: Data(text.utf8)).questions.compactMap { q in
            let yes = Set(q.yes).intersection(ids), no = Set(q.no).intersection(ids)
            guard !yes.subtracting(no).isEmpty, !no.subtracting(yes).isEmpty else { return nil }
            return NarrowingEngine.NoteQuestion(name: q.name, question: q.question, yes: yes, no: no)
        }
    }
}
