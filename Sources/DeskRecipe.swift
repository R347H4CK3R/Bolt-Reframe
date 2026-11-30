import Foundation

struct DeskRecipe: Decodable, Sendable {
    let version: Int
    let name: String
    let steps: [ToolCall]

    static func permittedDownload(_ text:String) throws -> URL {
        let hosts:Set<String>=["raw.githubusercontent.com","gist.githubusercontent.com"]
        guard let url=URL(string:text),let u=URLComponents(url:url,resolvingAgainstBaseURL:false),
              u.scheme=="https",let host=u.host,hosts.contains(host.lowercased()),u.port==nil,
              u.user==nil,u.password==nil,u.fragment==nil,u.query==nil,u.path.hasPrefix("/"),u.path.count>1 else {
            throw OneKitError.message("Enter an HTTPS raw GitHub or Gist URL without credentials or a query.")
        }
        return url
    }

    static func opened(_ data:Data) throws -> DeskRecipe {
        guard data.count <= 65_536 else {throw OneKitError.message("Recipe exceeds 64 KiB.")}
        let item=try JSONDecoder().decode(DeskRecipe.self,from:data)
        guard item.version==1,!item.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,item.name.count<=60,
              (1...8).contains(item.steps.count) else {throw OneKitError.message("Expected a version 1 recipe with 1–8 steps.")}
        for step in item.steps {
            guard let spec=ToolManifest.expected.first(where:{$0.name==step.tool}),
                  Set(spec.args)==Set(step.args.keys),step.args.values.allSatisfy({$0.utf8.count<=4_000}) else {
                throw OneKitError.message("Unknown tool, wrong arguments, or oversized input.")
            }
        }
        return item
    }
    func run(in core:ToolCore) throws -> String {
        var previous=""
        var audit:[String]=[]
        for (i,step) in steps.enumerated() {
            let values=step.args.mapValues {arg in
                if arg=="$previous" {return String(previous.prefix(1_200))}
                return arg
            }
            previous=try core.run(ToolCall(tool:step.tool,args:values))
            audit.append("\(i+1). \(step.tool):\n\(previous.prefix(900))")
        }
        return audit.joined(separator:"\n\n")
    }
}
