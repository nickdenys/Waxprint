import Foundation
import Synchronization
import Testing
@testable import Waxprint

/// The add flow against a stubbed Discogs that can fail a field or lose the
/// response to an add that went through.
@Suite(.serialized)
struct CollectionAdderTests {
    static let media = "Very Good Plus (VG+)", sleeve = "Near Mint (NM or M-)"

    func adder() -> CollectionAdder {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubCollection.self]
        let client = DiscogsClient(token: "test", session: URLSession(configuration: config))
        return CollectionAdder(client: client, username: "nick", releaseID: 22397635)
    }

    func posts(_ suffix: String) -> Int {
        StubCollection.state.withLock { $0.requests }.filter { $0.hasPrefix("POST") && $0.contains(suffix) }.count
    }

    @Test func addsOnceAndRetriesOnlyTheFailedField() async {
        StubCollection.reset { $0.fieldFailures = [2: 1] }
        let adder = adder()
        adder.values = [1: Self.media, 2: Self.sleeve, 3: "Bought in Ghent"]
        await adder.save(folderID: 5)
        #expect(adder.instanceID == 100)
        #expect(adder.savedFields == [1, 3])
        #expect(Set(adder.failedFields.keys) == [2])
        #expect(!adder.isDone)

        await adder.save(folderID: 5)
        #expect(adder.isDone)
        #expect(posts("/releases/22397635 ") == 1)
        #expect(posts("/fields/1") == 1)
        #expect(posts("/fields/2") == 2)
        let sent = StubCollection.state.withLock { $0.requests }.first { $0.contains("/fields/1") }
        #expect(sent?.contains(#""value":"Very Good Plus (VG+)""#) == true)
    }

    @Test func lostAddResponseNeverAddsASecondCopy() async {
        StubCollection.reset { $0.instances = [(7, 5)]; $0.addFailsAfterAdding = 1 }
        let adder = adder()
        adder.values = [1: Self.media]
        await adder.save(folderID: 5)
        #expect(adder.addError != nil)
        #expect(adder.existing?.map(\.id) == [7])

        await adder.save(folderID: 5)
        #expect(adder.isDone)
        #expect(adder.instanceID == 100)
        #expect(posts("/releases/22397635 ") == 1)
        #expect(StubCollection.state.withLock { $0.instances.map(\.id) } == [7, 100])
    }

    @Test func recoveredCopyKeepsTheFolderItWentTo() async {
        StubCollection.reset { $0.addFailsAfterAdding = 1 }
        let adder = adder()
        adder.values = [1: Self.media]
        await adder.save(folderID: 5)
        #expect(adder.addAttempted)
        // Another folder on retry: the copy is already in 5, so fields go there.
        await adder.save(folderID: 9)
        #expect(adder.folderID == 5)
        #expect(posts("/folders/9/") == 0)
        #expect(posts("/folders/5/releases/22397635/instances/100/fields/1") == 1)
    }

    @Test func valuesEnteredAfterAddingStillSave() async {
        StubCollection.reset { _ in }
        let adder = adder()
        adder.values = [1: Self.media]
        await adder.save(folderID: 5)
        #expect(adder.isDone)

        adder.values[2] = Self.sleeve
        #expect(!adder.isDone)
        #expect(adder.unsaved == [2: Self.sleeve])
        await adder.save(folderID: 5)
        #expect(adder.isDone)
        #expect(posts("/releases/22397635 ") == 1)
        #expect(posts("/fields/2") == 1)
    }

    @Test func clearingAFailedFieldFinishes() async {
        StubCollection.reset { $0.fieldFailures = [2: 5] }
        let adder = adder()
        adder.values = [1: Self.media, 2: Self.sleeve]
        await adder.save(folderID: 5)
        #expect(Set(adder.failedFields.keys) == [2])

        adder.values[2] = ""
        await adder.save(folderID: 5)
        #expect(adder.failedFields.isEmpty)
        #expect(adder.isDone)
    }
}

/// A fake Discogs collection: GET lists copies, POST to a folder adds one,
/// POST to a field saves it unless told to fail.
nonisolated final class StubCollection: URLProtocol {
    struct State {
        var requests: [String] = []
        var instances: [(id: Int, folder: Int)] = []
        var nextInstance = 100
        var addFailsAfterAdding = 0
        var fieldFailures: [Int: Int] = [:]
    }

    static let state = Mutex(State())

    static func reset(_ change: (inout State) -> Void) {
        state.withLock { s in
            s = State()
            change(&s)
        }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let method = request.httpMethod ?? "GET"
        let path = request.url!.path
        var body = ""
        if let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable, case let n = stream.read(&buffer, maxLength: buffer.count), n > 0 {
                body += String(decoding: buffer[..<n], as: UTF8.self)
            }
            stream.close()
        }
        let (status, reply) = Self.state.withLock { s -> (Int, String) in
            s.requests.append("\(method) \(path) \(body)")
            if method == "GET" {
                return (200, #"{"releases":["# + s.instances.map { #"{"instance_id":\#($0.id),"folder_id":\#($0.folder)}"# }.joined(separator: ",") + "]}")
            }
            if path.contains("/fields/"), let id = Int(path.split(separator: "/").last!) {
                if let left = s.fieldFailures[id], left > 0 {
                    s.fieldFailures[id] = left - 1
                    return (500, "")
                }
                return (204, "")
            }
            let id = s.nextInstance
            s.nextInstance += 1
            let parts = path.split(separator: "/")
            let folder = parts.firstIndex(of: "folders").flatMap { Int(parts[$0 + 1]) } ?? 0
            s.instances.append((id, folder))
            if s.addFailsAfterAdding > 0 {
                s.addFailsAfterAdding -= 1
                return (500, "")
            }
            return (201, #"{"instance_id":\#(id)}"#)
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(reply.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
