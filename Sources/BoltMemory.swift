import Foundation

enum BoltMemoryError: Error { case empty, tooLong, full, invalidEvidence }

struct PublicReleaseKey: Hashable, Codable, Sendable {
    let slug: String

    init?(_ value:String) {
        let parts = value.trimmingCharacters(in:.whitespacesAndNewlines).split(separator:"/",omittingEmptySubsequences:false)
        guard parts.count == 2 else {return nil}
        let owner = String(parts[0]), repo = String(parts[1])
        guard owner.range(of:"^[A-Za-z0-9](?:[A-Za-z0-9-]{0,37}[A-Za-z0-9])?$",options:.regularExpression) != nil,
              repo.range(of:"^[A-Za-z0-9_.-]{1,100}$",options:.regularExpression) != nil,
              repo != ".", repo != ".." else {return nil}
        slug = "\(owner)/\(repo)".lowercased()
    }

    init(from decoder:any Decoder) throws {
        let box=try decoder.singleValueContainer()
        let value=try box.decode(String.self)
        guard let key=Self(value) else {throw DecodingError.dataCorruptedError(in:box,debugDescription:"Invalid public release key")}
        self=key
    }

    func encode(to encoder:any Encoder) throws {
        var box=encoder.singleValueContainer()
        try box.encode(slug)
    }

    func matches(_ url:URL) -> Bool {
        guard let c=URLComponents(url:url,resolvingAgainstBaseURL:false),
              c.scheme == "https", c.host?.lowercased() == "github.com", c.port == nil,
              c.user == nil, c.password == nil, c.query == nil, c.fragment == nil else {return false}
        let fields=c.path.split(separator:"/",omittingEmptySubsequences:true)
        return fields.count >= 5 && fields[0].lowercased()+"/"+fields[1].lowercased()==slug
            && fields[2]=="releases" && fields[3]=="tag"
    }
}

struct BoltMemory: Sendable {
    struct Note: Identifiable, Codable, Sendable {
        let id:UUID
        let text:String
        let saved:Date
    }
    struct Watch: Identifiable, Codable, Sendable {
        var id:PublicReleaseKey {key}
        let key:PublicReleaseKey
        let added:Date
        var tag:String?
        var page:URL?
        var attempted:Date?
        var checked:Date?
        var changed:Date?
        var needsRetry:Bool = false
    }
    struct ArticleCheck: Equatable, Sendable {
        let pageID: Int64
        let followedAt: Date
        let instanceID: UUID?
    }
    struct ArticleWatch: Identifiable, Codable, Sendable {
        var id: Int64 { pageID }
        let pageID: Int64
        let added: Date
        var instanceID: UUID?
        var title: String?
        var check: ArticleCheck { ArticleCheck(pageID: pageID, followedAt: added, instanceID: instanceID) }
        var revisionID: Int64?
        var editedAt: Date?
        var checked: Date?
        var attempted: Date?
        var needsRetry = false
    }
    private struct Snapshot: Codable, Sendable {
        var notes:[Note] = []
        var watches:[Watch] = []
        var articles: [ArticleWatch]?
    }
    private let file:URL
    private var state:Snapshot
    var notes:[Note] {state.notes}
    var watches:[Watch] {state.watches}
    var articles: [ArticleWatch] { state.articles ?? [] }

    static func open(_ file:URL) throws -> Self {
        let data:Data
        do {data=try Data(contentsOf:file)}
        catch let error as CocoaError where error.code == .fileReadNoSuchFile {return Self(file:file,state:Snapshot())}
        return Self(file:file,state:try JSONDecoder().decode(Snapshot.self,from:data))
    }

    @discardableResult
    mutating func remember(_ text:String,now:Date) throws -> Note {
        let cleaned=text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !cleaned.isEmpty else {throw BoltMemoryError.empty}
        guard cleaned.utf8.count <= 1600 else {throw BoltMemoryError.tooLong}
        guard notes.count < 2500 else {throw BoltMemoryError.full}
        var next=state
        let note=Note(id:UUID(),text:cleaned,saved:now)
        next.notes.insert(note,at:0)
        try save(next)
        return note
    }
    mutating func remove(_ id:UUID) throws {
        var next=state
        next.notes.removeAll {$0.id == id}
        try save(next)
    }
    mutating func follow(_ key:PublicReleaseKey,now:Date) throws {
        guard !watches.contains(where:{$0.key == key}) else {return}
        guard watches.count < 30 else {throw BoltMemoryError.full}
        var next=state
        next.watches.append(Watch(key:key,added:now))
        try save(next)
    }
    mutating func unfollow(_ key:PublicReleaseKey) throws {
        var next=state
        next.watches.removeAll {$0.key == key}
        try save(next)
    }

    func due(at now:Date,limit:Int=2) -> [PublicReleaseKey] {
        Array(watches.filter { watch in
            guard let timestamp=watch.attempted else {return true}
            return now.timeIntervalSince(timestamp) >= (watch.needsRetry ? 3600 : 86_400)
        }.sorted { left,right in
            let l=left.attempted ?? .distantPast, r=right.attempted ?? .distantPast
            return l == r ? left.key.slug < right.key.slug : l < r
        }.prefix(max(0,limit)).map(\.key))
    }
    mutating func record(_ key:PublicReleaseKey,tag:String,page:URL,now:Date) throws {
        guard let index=state.watches.firstIndex(where:{$0.key == key}) else {return}
        guard !tag.isEmpty,tag.utf8.count <= 256,key.matches(page) else {throw BoltMemoryError.invalidEvidence}
        var next=state
        if next.watches[index].tag != tag {next.watches[index].changed=now}
        next.watches[index].tag=tag
        next.watches[index].page=page
        next.watches[index].checked=now
        next.watches[index].attempted=now
        next.watches[index].needsRetry=false
        try save(next)
    }
    mutating func failed(_ key:PublicReleaseKey,now:Date) throws {
        guard let index=state.watches.firstIndex(where:{$0.key == key}) else {return}
        var next=state
        next.watches[index].attempted=now
        next.watches[index].needsRetry=true
        try save(next)
    }

    mutating func followArticle(_ pageID: Int64, title: String? = nil, at now: Date) throws {
        _ = try WikiRevision.metadataURL(pageID: pageID)
        guard !articles.contains(where: { $0.pageID == pageID }) else { return }
        guard articles.count < 20 else { throw BoltMemoryError.full }
        var next = state
        let label = title.map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120)) }
        next.articles = articles + [ArticleWatch(pageID: pageID, added: now, instanceID: UUID(), title: label)]
        try save(next)
    }

    mutating func unfollowArticle(_ pageID: Int64) throws {
        var next = state
        next.articles = articles.filter { $0.pageID != pageID }
        try save(next)
    }

    func dueArticles(at now: Date, limit: Int = 2) -> [Int64] {
        let due = articles.filter { item in
            item.attempted.map { now.timeIntervalSince($0) >= (item.needsRetry ? 3_600 : 86_400) } ?? true
        }.sorted { a, b in
            let l = a.attempted ?? .distantPast
            let r = b.attempted ?? .distantPast
            return l == r ? a.pageID < b.pageID : l < r
        }
        return Array(due.prefix(max(0, min(limit, 8))).map(\.pageID))
    }

    enum PublicRefreshItem: Equatable, Sendable {
        case release(PublicReleaseKey)
        case article(Int64)
    }

    func publicRefreshBatch(at now: Date, limit: Int) -> [PublicRefreshItem] {
        let capacity = min(max(0, limit), 8)
        guard capacity > 0 else { return [] }
        let releases = due(at: now, limit: capacity)
        let wiki = dueArticles(at: now, limit: capacity)
        if capacity == 1, let release = releases.first, let article = wiki.first {
            let releaseAttempt = watches.first { $0.key == release }?.attempted ?? .distantPast
            let articleAttempt = articles.first { $0.pageID == article }?.attempted ?? .distantPast
            return releaseAttempt <= articleAttempt ? [.release(release)] : [.article(article)]
        }
        var batch: [PublicRefreshItem] = []
        for index in 0..<max(releases.count, wiki.count) {
            if index < releases.count { batch.append(.release(releases[index])) }
            if index < wiki.count { batch.append(.article(wiki[index])) }
            if batch.count >= capacity { break }
        }
        return Array(batch.prefix(capacity))
    }

    func beginArticleCheck(_ pageID: Int64) -> ArticleCheck? {
        articles.first(where: { $0.pageID == pageID })?.check
    }

    mutating func recordArticle(_ revision: WikiRevision, for check: ArticleCheck, at now: Date) throws {
        guard revision.pageID == check.pageID else { throw BoltMemoryError.invalidEvidence }
        guard let index = articles.firstIndex(where: { $0.check == check }) else { return }
        guard revision.revisionID > 0, revision.editedAt <= now.addingTimeInterval(300) else { throw BoltMemoryError.invalidEvidence }
        var values = articles
        var item = values[index]
        item.revisionID = revision.revisionID
        item.editedAt = revision.editedAt
        item.checked = now
        item.attempted = now
        item.needsRetry = false
        values[index] = item
        var next = state
        next.articles = values
        try save(next)
    }

    mutating func failedArticle(_ check: ArticleCheck, at now: Date) throws {
        guard let index = articles.firstIndex(where: { $0.check == check }) else { return }
        var values = articles
        values[index].attempted = now
        values[index].needsRetry = true
        var next = state
        next.articles = values
        try save(next)
    }

    func relevant(to text:String) -> [Note] {
        let terms=Self.terms(text)
        guard !terms.isEmpty else {return []}
        var scored:[(note:Note,score:Int)] = []
        for note in notes {
            let score=Self.terms(note.text).intersection(terms).count
            if score > 0 {scored.append((note,score))}
        }
        scored.sort {left,right in
            if left.score != right.score {return left.score > right.score}
            return left.note.saved > right.note.saved
        }
        return scored.prefix(2).map { pair in pair.note }
    }

    private static func terms(_ text:String) -> Set<String> {
        Set(text.lowercased().split(whereSeparator:{!$0.isLetter && !$0.isNumber})
            .filter {$0.count>=3}.map(String.init))
            .subtracting(["the","and","you","that","this","for","with","could","would","what","when","how","can"])
    }

    private mutating func save(_ next:Snapshot) throws {
        try FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
        #if os(iOS)
        try JSONEncoder().encode(next).write(to:file,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
        #else
        try JSONEncoder().encode(next).write(to:file,options:.atomic)
        #endif
        state=next
    }
}
