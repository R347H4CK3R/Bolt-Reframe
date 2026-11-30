import Foundation

@main
struct ArticleMemoryChecks {
    enum Failure: Error { case missingTicket, staleMutation }
    static func main() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        let file = path.appendingPathComponent("memory-v1.json")
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        try Data("{\"notes\":[],\"watches\":[]}".utf8).write(to: file)
        let now = Date(timeIntervalSince1970: 1796000000)
        var state = try BoltMemory.open(file)
        precondition(state.articles.isEmpty && state.beginArticleCheck(3901) == nil)
        let rev = WikiRevision(pageID: 3901, revisionID: 123, editedAt: now.addingTimeInterval(-600))
        try state.followArticle(3901, at: now)
        guard let ticket = state.beginArticleCheck(3901) else { throw Failure.missingTicket }
        try state.followArticle(3901, at: now)
        precondition(state.beginArticleCheck(3901) == ticket && state.dueArticles(at: now) == [3901])
        try state.recordArticle(rev, for: ticket, at: now)
        precondition(state.articles.count == 1)
        precondition(state.dueArticles(at: now.addingTimeInterval(86_399)).isEmpty)
        precondition(state.dueArticles(at: now.addingTimeInterval(86_400)) == [3901])
        try state.failedArticle(ticket, at: now)
        let saved = try BoltMemory.open(file)
        precondition(saved.articles.first?.revisionID == 123 && saved.articles.first?.needsRetry == true)
        precondition(saved.beginArticleCheck(3901) == ticket)
        precondition(saved.dueArticles(at: now.addingTimeInterval(3_599)).isEmpty)
        precondition(saved.dueArticles(at: now.addingTimeInterval(3_600)) == [3901])
        try state.unfollowArticle(3901)
        try state.recordArticle(rev, for: ticket, at: now)
        try state.failedArticle(ticket, at: now)
        precondition(state.articles.isEmpty)
        // Same timestamp deliberately: the watch identity must not be the time alone.
        try state.followArticle(3901, at: now)
        guard let replacement = state.beginArticleCheck(3901) else { throw Failure.missingTicket }
        precondition(replacement != ticket)
        try state.recordArticle(rev, for: ticket, at: now)
        try state.failedArticle(ticket, at: now)
        let refollowed = try BoltMemory.open(file)
        guard refollowed.articles.first?.revisionID == nil, refollowed.articles.first?.attempted == nil,
              refollowed.articles.first?.needsRetry == false else { throw Failure.staleMutation }
        try state.recordArticle(rev, for: replacement, at: now)
        precondition(state.articles.first?.revisionID == 123)
        try state.unfollowArticle(3901)
        let empty = try BoltMemory.open(file)
        precondition(empty.articles.isEmpty)
        // Experimental old article snapshots predate persistent instance IDs.
        let old = "{\"notes\":[],\"watches\":[],\"articles\":[{\"pageID\":3901,\"added\":0,\"needsRetry\":false}]}"
        try Data(old.utf8).write(to: file)
        state = try BoltMemory.open(file)
        guard let legacy = state.beginArticleCheck(3901) else { throw Failure.missingTicket }
        precondition(legacy.instanceID == nil)
        try state.recordArticle(rev, for: legacy, at: now)
        precondition(state.articles.first?.revisionID == 123)
        // Current app builds the refresh batch using only the GitHub due list.
        let keys = ["alpha/test", "bravo/test", "charlie/test"].compactMap(PublicReleaseKey.init)
        precondition(keys.count == 3)
        for key in keys { try state.follow(key, now: now) }
        try state.followArticle(4001, at: now)
        try state.followArticle(4002, at: now)
        let firstBatch = state.due(at: now, limit: 2).map(\.slug)
        guard firstBatch == ["alpha/test", "wiki:4001"] else {
            throw NSError(domain: "SourceRefreshBudget", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "A full GitHub queue excluded a due Wikipedia watch"
            ])
        }
        print("PASS explicit follow, both legacy formats, due windows, and discard stale success and failure")
    }
}
