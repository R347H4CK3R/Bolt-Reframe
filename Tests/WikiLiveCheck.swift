import Foundation

@main
struct WikiLiveCheck {
    @MainActor
    static func main() async throws {
        let network = BoltNetwork()
        network.set(.offline)
        do {
            _ = try await network.latestArticleRevision(12)
            throw CheckError.offlineReturnedData
        } catch BoltConnectionError.offline {
            print("PASS article transport rejects Offline before opening a connection")
        }
        network.set(.auto)
        let article = try await network.latestArticleRevision(12)
        guard article.pageID == 12, article.revisionID > 0,
              article.editedAt <= Date().addingTimeInterval(300) else {
            throw CheckError.invalidLiveMetadata
        }
        print("PASS live public Wikipedia revision metadata, numeric page ID 12")
    }

    enum CheckError: Error { case offlineReturnedData, invalidLiveMetadata }
}
