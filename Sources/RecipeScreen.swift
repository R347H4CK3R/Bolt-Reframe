import Foundation
import SwiftUI
import UniformTypeIdentifiers

private final class NoRecipeRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest,completionHandler:@escaping @Sendable (URLRequest?)->Void) {
        completionHandler(nil)
    }
}

enum RecipeDownloads {
    static func fetch(_ text:String) async throws -> Data {
        let url=try DeskRecipe.permittedDownload(text)
        let cfg=URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest=18;cfg.timeoutIntervalForResource=22
        cfg.httpShouldSetCookies=false;cfg.urlCache=nil
        let session=URLSession(configuration:cfg,delegate:NoRecipeRedirect(),delegateQueue:nil)
        defer {session.invalidateAndCancel()}
        let (stream,response)=try await session.bytes(from:url)
        guard let http=response as? HTTPURLResponse,http.statusCode==200,
              http.expectedContentLength<=65_536 else {throw OneKitError.message("Recipe download rejected or too large.")}
        var data=Data()
        for try await b in stream {
            if data.count>=65_536 {throw OneKitError.message("Recipe download is too large.")}
            data.append(b)
        }
        return data
    }
}

struct RecipeScreen: View {
    @Environment(\.dismiss) private var dismiss
    @State private var urlText=""
    @State private var recipe:DeskRecipe?
    @State private var status=""
    @State private var busy=false
    @State private var pick=false
    @State private var askDownload=false

    var body: some View {
        NavigationStack {
            Form {
                Section("Get a recipe") {
                    Text("Recipes use tools already installed in OneKit. They cannot add native code. Import from Files offline, or download a raw GitHub JSON file if you choose.")
                        .font(.footnote)
                    TextField("HTTPS raw GitHub URL",text:$urlText)
                        .autocorrectionDisabled().textInputAutocapitalization(.never).keyboardType(.URL)
                    Button("Download recipe",systemImage:"arrow.down.circle") {askDownload=true}
                        .disabled(busy || urlText.isEmpty)
                    Button("Import recipe from Files",systemImage:"doc") {pick=true}
                        .disabled(busy)
                    Button("Use sample recipe",systemImage:"sparkles") {
                        open(Data(#"{"version":1,"name":"Clean and count","steps":[{"tool":"normalize_whitespace","args":{"text":"one   two three"}},{"tool":"text_stats","args":{"text":"$previous"}}]}"#.utf8))
                    }
                }
                if let recipe {
                    Section("Review: "+recipe.name) {
                        ForEach(Array(recipe.steps.enumerated()),id:\.offset) { item in
                            VStack(alignment:.leading) {
                                Text(item.element.tool).font(.headline)
                                ForEach(item.element.args.keys.sorted(),id:\.self) { key in
                                    Text(key+": "+String((item.element.args[key] ?? "").prefix(170))).font(.caption)
                                }
                            }
                        }
                        Button("Run reviewed recipe",systemImage:"play") {run(recipe)}
                    }
                }
                if !status.isEmpty {Section("Result"){Text(status).font(.footnote.monospaced()).textSelection(.enabled)}}
            }
            .navigationTitle("Tool recipes")
            .toolbar {Button("Done") {dismiss()}}
            .confirmationDialog("Download this JSON recipe?",isPresented:$askDownload,titleVisibility:.visible) {
                Button("Download") {download()}
                Button("Cancel",role:.cancel){}
            } message: {Text("OneKit will connect to the address you entered. It won’t run the recipe until you review it and tap Run.")}
            .fileImporter(isPresented:$pick,allowedContentTypes:[.json]) { result in
                do {
                    let file=try result.get();let access=file.startAccessingSecurityScopedResource()
                    defer {if access {file.stopAccessingSecurityScopedResource()}}
                    let h=try FileHandle(forReadingFrom:file);defer {try? h.close()}
                    open(try h.read(upToCount:65_537) ?? Data())
                } catch {status=error.localizedDescription}
            }
        }
    }
    private func open(_ data:Data) {
        recipe=nil
        do {recipe=try DeskRecipe.opened(data);status="Review each step before running."}
        catch {status=error.localizedDescription}
    }
    private func download() {
        let address=urlText.trimmingCharacters(in:.whitespacesAndNewlines)
        busy=true; recipe=nil;status="Downloading…"
        Task {
            defer {busy=false}
            do {open(try await RecipeDownloads.fetch(address))}
            catch {status=error.localizedDescription}
        }
    }
    private func run(_ recipe:DeskRecipe) {
        do {status=try recipe.run(in:ToolCore(folder:Storage.workspace()))}
        catch {status=error.localizedDescription}
    }
}
