import Foundation

@main
struct ArticleMemoryChecks {
    static func main() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        let file = path.appendingPathComponent("memory-v1.json")
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        try Data("{\"notes\":[],\"watches\":[]}".utf8).write(to: file)
        let now = Date(timeIntervalSince1970: 1796000000)
        var state = try BoltMemory.open(file)
        precondition(state.articles.isEmpty)
        let rev = WikiRevision(pageID: 3901, revisionID: 123, editedAt: now.addingTimeInterval(-600))
        try state.recordArticle(rev, at: now)
        precondition(state.articles.isEmpty)
        try state.followArticle(3901, at: now)
        try state.followArticle(3901, at: now)
        precondition(state.dueArticles(at: now) == [3901])
        try state.recordArticle(rev, at: now)
        precondition(state.articles.count == 1)
        precondition(state.dueArticles(at: now.addingTimeInterval(86_399)).isEmpty)
        precondition(state.dueArticles(at: now.addingTimeInterval(86_400)) == [3901])
        try state.failedArticle(3901, at: now)
        let saved = try BoltMemory.open(file)
        precondition(saved.articles.first?.revisionID == 123 && saved.articles.first?.needsRetry == true)
        precondition(saved.dueArticles(at: now.addingTimeInterval(3_599)).isEmpty)
        precondition(saved.dueArticles(at: now.addingTimeInterval(3_600)) == [3901])
        try state.unfollowArticle(3901)
        let empty = try BoltMemory.open(file)
        precondition(empty.articles.isEmpty)
        // Model a suspended read that completes after the same page has been followed again.
        let retryAt = now.addingTimeInterval(1200)
        try state.followArticle(3901, at: retryAt)
        try state.unfollowArticle(3901)
        try state.followArticle(3901, at: retryAt.addingTimeInterval(1))
        try state.recordArticle(rev, at: retryAt.addingTimeInterval(2))
        let refollowed = try BoltMemory.open(file)
        guard refollowed.articles.first?.revisionID == nil else {
            throw NSError(domain: "StaleArticleWatch", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "A stale response wrote into a replacement watch"
            ])
        }
        print("PASS explicit follow, legacy migration, due windows, failure retention, and local delete")
    }
}
