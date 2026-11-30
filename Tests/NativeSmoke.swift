import Foundation

@main
struct NativeSmoke {
    struct Fixture: Decodable {
        var tool: String
        var args: [String:String]
        var expected: String
    }
    static func log(_ line: String) {
        try? FileHandle.standardOutput.write(contentsOf:Data((line+"\n").utf8))
    }
    static func main() async throws {
        guard CommandLine.arguments.count==2 else {throw OneKitError.message("Pass one packed GGUF.")}
        let top=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder=top.appendingPathComponent("ImportedText")
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:top)}
        try Data("Valve label: east service inlet.\nCheck fixture after valve placement.\n".utf8)
            .write(to:folder.appendingPathComponent("pump-room-demo.txt"))
        try ToolCore(folder:folder).desk.saveFromUser("Pump memo","Use chalk.")
        let model=LocalModel()
        let file=URL(fileURLWithPath:CommandLine.arguments[1])
        let cases=try JSONDecoder().decode([Fixture].self,from:Data(contentsOf:URL(fileURLWithPath:"Tests/model-tool-fixtures.json")))
        guard cases.count==35, Set(cases.map(\.tool))==Set(ToolManifest.expected.map(\.name)) else {throw OneKitError.message("Tool fixtures do not cover the complete register.")}
        var failures=0
        for f in cases {
            do {
                let encoded=try JSONSerialization.data(withJSONObject:f.args,options:[.sortedKeys,.withoutEscapingSlashes])
                let arg=String(decoding:encoded,as:UTF8.self)
                let prompt="Call the \(f.tool) tool with exactly these string arguments: \(arg). Use its tool result to answer."
                let reply=try await model.answer(prompt,file:file,workspace:folder,prior:[])
                let matched=reply.embeddedToolCount==35 && reply.trace.first?.name==f.tool &&
                    reply.trace.first?.success==true && reply.trace.first?.output.contains(f.expected)==true
                if matched {log("PASS "+f.tool)}
                else {
                    failures+=1
                    log("FAIL \(f.tool) answer=\(reply.text.debugDescription) trace=\(reply.trace.map {$0.name+":"+String($0.success)+":"+$0.output}.joined(separator:" | ").debugDescription)")
                }
            } catch {
                failures+=1;log("FAIL \(f.tool): \(error.localizedDescription)")
            }
        }
        log("RESULT \(cases.count-failures)/\(cases.count) exact packed-model tool calls")
        if failures>0 {exit(1)}
    }
}
