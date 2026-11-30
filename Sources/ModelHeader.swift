import Foundation

struct ModelHeaderPlan: Decodable {
    let oldBytes: Int
    let oldSHA: String
    let newBytes: Int
    let newSHA: String
    let count: Int
    let metadataEnd: Int
    let tableEnd: Int
    let dataStart: Int
    let alignment: Int

    private func le<T: FixedWidthInteger>(_ n: T) -> Data {
        var value=n.littleEndian
        return Swift.withUnsafeBytes(of:&value) { Data($0) }
    }

    func rewrite(_ original: Data, manifest: Data) throws -> Data {
        guard dataStart==original.count, original.count<=16_777_216,
              24<=metadataEnd,metadataEnd<=tableEnd,tableEnd<=dataStart,
              alignment>=8,alignment<=4096,alignment & (alignment-1)==0,
              oldBytes>dataStart,newBytes>=oldBytes,(1...512).contains(count),
              original.prefix(8)==Data([71,71,85,70,3,0,0,0]),
              original.subdata(in:16..<24)==le(UInt64(count)) else {
            throw OneKitError.message("Model import header does not match the pinned format.")
        }
        let raw=Data(String(decoding:manifest,as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines).utf8)
        _=try ToolManifest.select(raw)
        let key=Data("onekit.tools.v1".utf8)
        var result=original.subdata(in:0..<metadataEnd)
        result.replaceSubrange(16..<24,with:le(UInt64(count+1)))
        result.append(le(UInt64(key.count)));result.append(key)
        result.append(le(UInt32(8)))
        result.append(le(UInt64(raw.count)));result.append(raw)
        result.append(original.subdata(in:metadataEnd..<tableEnd))
        result.append(Data(repeating:0,count:(alignment - result.count%alignment)%alignment))
        guard result.count-dataStart == newBytes-oldBytes else {
            throw OneKitError.message("Model pack header length did not match the pinned output.")
        }
        return result
    }
}
