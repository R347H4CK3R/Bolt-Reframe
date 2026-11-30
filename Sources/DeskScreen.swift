import SwiftUI

struct DeskScreen: View {
    @Environment(\.dismiss) private var dismiss
    @State private var filename = ""
    @State private var bodyText = ""
    @State private var program = DeskCore.sample
    @State private var output = ""
    @State private var notices: [String] = []
    @State private var status = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Private notes") {
                    TextField("Note name",text:$filename)
                    TextEditor(text:$bodyText).frame(minHeight:72).accessibilityLabel("Note contents")
                    Button("Save note",systemImage:"square.and.arrow.down") {
                        withDesk { try $0.saveFromUser(filename,bodyText);status="Note saved locally." }
                    }
                    .disabled(filename.isEmpty)
                    ForEach(notices,id:\.self) { name in
                        Button(name,systemImage:"doc.text") {
                            withDesk { let text=try $0.read(name);filename=name;bodyText=text;status="Note opened." }
                        }
                    }
                    if !status.isEmpty {Text(status).foregroundStyle(.secondary)}
                }
                Section("Guest CPU") {
                    Text("An isolated 64-bit stack computer for simple programs. It cannot run Windows, macOS, or commands on your iPhone.")
                        .font(.footnote).foregroundStyle(.secondary)
                    TextEditor(text:$program)
                        .font(.body.monospaced())
                        .frame(minHeight:112)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .accessibilityLabel("Guest program")
                    Button("Run program",systemImage:"play") {
                        do { output=try DeskCore.execute(program) }
                        catch { output=error.localizedDescription }
                    }
                    if !output.isEmpty {Text(output).font(.body.monospaced()).textSelection(.enabled)}
                    DisclosureGroup("Instruction reference") {Text(DeskCore.help).font(.footnote.monospaced())}
                }
            }
            .navigationTitle("Virtual Desk")
            .toolbar {Button("Done") { dismiss() }}
            .onAppear { withDesk { _ in } }
        }
    }
    private func withDesk(_ work:(DeskCore)throws -> Void) {
        do {let desk=try Storage.desk();try work(desk);notices=try desk.notes()}
        catch {status=error.localizedDescription}
    }
}
