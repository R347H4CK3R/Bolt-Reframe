import Foundation

@main
struct HeaderParity {
    static func main() throws {
        guard CommandLine.arguments.count==3 else { throw OneKitError.message("Pass exact stock and packed GGUF paths.") }
        let plan=try JSONDecoder().decode(ModelHeaderPlan.self,from:Data(contentsOf:URL(fileURLWithPath:"ModelPack/packing-plan.json")))
        let manifest=try Data(contentsOf:URL(fileURLWithPath:"ModelPack/onekit-tools.json"))
        let raw=try FileHandle(forReadingFrom:URL(fileURLWithPath:CommandLine.arguments[1]))
        let patched=try FileHandle(forReadingFrom:URL(fileURLWithPath:CommandLine.arguments[2]))
        defer { try? raw.close();try? patched.close() }
        let base=try raw.read(upToCount:plan.dataStart) ?? Data()
        let actual=try plan.rewrite(base,manifest:manifest)
        guard try patched.read(upToCount:actual.count)==actual else {
            throw OneKitError.message("The Swift iPhone import header differs from the Python model pack.")
        }
        print("PASS Swift import header matches the verified model pack byte-for-byte.")
    }
}
