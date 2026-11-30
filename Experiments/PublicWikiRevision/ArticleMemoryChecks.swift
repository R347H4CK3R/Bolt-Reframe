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
        // A two-request iOS background batch reserves a spot for each due source type.
        let keys = ["alpha/test", "bravo/test", "charlie/test"].compactMap(PublicReleaseKey.init)
        precondition(keys.count == 3)
        for key in keys { try state.follow(key, now: now) }
        try state.followArticle(4001, at: now)
        try state.followArticle(4002, at: now)
        precondition(state.publicRefreshBatch(at: now, limit: -99).isEmpty)
        precondition(state.publicRefreshBatch(at: now, limit: 2) == [.release(keys[0]), .article(4001)])
        precondition(state.publicRefreshBatch(at: now, limit: 8) == [.release(keys[0]), .article(4001), .release(keys[1]), .article(4002), .release(keys[2])])
        guard let repoURL = URL(string: "https://github.com/alpha/test/releases/tag/v1") else { throw Failure.missingTicket }
        try state.record(keys[0], tag: "v1", page: repoURL, now: now)
        precondition(state.publicRefreshBatch(at: now, limit: 2) == [.release(keys[1]), .article(4001)])
        try state.unfollow(keys[1])
        try state.unfollow(keys[2])
        precondition(state.publicRefreshBatch(at: now, limit: 1) == [.article(4001)])
        precondition(state.publicRefreshBatch(at: now, limit: 2) == [.article(4001), .article(4002)])
        for id in 4_010..<4_020 { try state.followArticle(Int64(id), at: now) }
        precondition(state.publicRefreshBatch(at: now, limit: Int.max).count == 8)
        print("PASS shared refresh budget, fair background slots, and single-source fill")
        print("PASS explicit follow, both legacy formats, due windows, and discard stale success and failure")
    }
}
