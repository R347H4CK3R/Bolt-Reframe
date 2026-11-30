import SwiftUI
import UniformTypeIdentifiers

struct LearnScreen: View {
    @State private var importing = false
    @State private var result: LearningReport?
    @State private var feedback: String?
    private let blue = Color(red:0.49,green:0.72,blue:1.0)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:18) {
                    VStack(alignment:.leading,spacing:10) {
                        Label("LEARN / 01",systemImage:"waveform.path.ecg")
                            .font(.caption.weight(.heavy)).foregroundStyle(blue)
                        Text("Progress you\ncan check.").font(.system(.largeTitle,design:.rounded).bold())
                        Text("Bolt stays on your iPhone. Your laptop trains candidates only while it’s idle.")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth:.infinity,alignment:.leading)
                    .padding(22)
                    .background(Color.blue.opacity(0.12),in:RoundedRectangle(cornerRadius:25))
                    if let result { evidence(result) }
                    else {
                        VStack(alignment:.leading,spacing:7) {
                            Text("No verified learning report yet").font(.headline)
                            Text("Import status_latest.json after a completed laptop run. A report won’t change your active model.")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth:.infinity,alignment:.leading)
                        .padding(18)
                        .background(.white.opacity(0.06),in:RoundedRectangle(cornerRadius:18))
                    }
                    Button("Import laptop report",systemImage:"arrow.down.document") { importing=true }
                        .buttonStyle(.borderedProminent).tint(blue)
                    if let feedback { Text(feedback).font(.footnote).foregroundStyle(.secondary).accessibilityLabel(feedback) }
                }
                .padding(18)
            }
            .navigationTitle("Learn")
            .background(Color(red:0.04,green:0.07,blue:0.14).ignoresSafeArea())
            .task { restore() }
            .fileImporter(isPresented:$importing,allowedContentTypes:[.json]) { outcome in
                do {
                    let url=try outcome.get()
                    try importReceipt(url)
                    feedback="Report imported. Your active model is unchanged."
                } catch { feedback=error.localizedDescription }
            }
        }
    }

    private func evidence(_ report: LearningReport) -> some View {
        VStack(alignment:.leading,spacing:11) {
            Label("Laptop report",systemImage:"laptopcomputer").font(.headline)
            if let d=report.delta, let a=d.before, let b=d.after, let n=d.cases {
                Text("\(a)/\(n) → \(b)/\(n) held-out checks").font(.title2.weight(.heavy)).foregroundStyle(blue)
                if d.status == "improved" {
                    ForEach(d.improved,id:\.self) { id in
                        Label(LearningReport.titles[id] ?? "Improved check",systemImage:"checkmark.circle.fill")
                    }
                } else {
                    Text(d.status == "regression" ? "A check regressed. Keep your current model." : "No new capability verified.")
                        .foregroundStyle(.secondary)
                }
            } else { Text("No held-out comparison was completed.").foregroundStyle(.secondary) }
            Text("\(report.examples) training examples · \(report.steps) optimizer steps")
                .font(.footnote).foregroundStyle(.secondary)
            Text("Candidate only • Not installed on this iPhone").font(.footnote.weight(.semibold))
        }
        .frame(maxWidth:.infinity,alignment:.leading)
        .padding(18)
        .background(.white.opacity(0.07),in:RoundedRectangle(cornerRadius:18))
    }

    private func receiptFile() throws -> URL { try Storage.home().appendingPathComponent("LaptopLearningReport.json") }

    private func importReceipt(_ url: URL) throws {
        let scoped=url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let meta=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey])
        guard meta.isRegularFile == true, meta.isSymbolicLink != true else { throw LearningReport.Invalid.receipt }
        let file=try FileHandle(forReadingFrom:url)
        defer { try? file.close() }
        let data=try file.read(upToCount:16_385) ?? Data()
        let report=try LearningReport.validated(data)
        try data.write(to:receiptFile(),options:.atomic)
        result=report
    }

    private func restore() {
        do {
            let url=try receiptFile()
            guard FileManager.default.fileExists(atPath:url.path) else {return}
            let file=try FileHandle(forReadingFrom:url)
            defer {try? file.close()}
            result=try LearningReport.validated(file.read(upToCount:16_385) ?? Data())
        } catch { feedback="The previous report couldn’t be read." }
    }
}
