import Foundation
@main struct TestPhotoOptions {
    static func main() {
        func check(_ value: Bool,_ why: String) { if !value { print("FAIL: \(why)"); exit(1) } }
        let good = BoltPhotoOptions(prompt:"  rain over a lake  ", avoid:" text, watermark ",seed:"4294967295",quality:.detail)
        check(good?.prompt=="rain over a lake" && good?.avoid=="text, watermark" && good?.seed==UInt32.max, "validate and normalize inputs")
        check(good?.steps==28, "detail uses bounded steps")
        check(BoltPhotoOptions(prompt:"x",avoid:"",seed:"42",quality:.draft)?.steps==12,"draft steps")
        check(BoltPhotoOptions(prompt:"x",avoid:"",seed:"42",quality:.balanced)?.steps==20,"original default unchanged")
        check(BoltPhotoOptions(prompt:"x",avoid:"",seed:"4294967296",quality:.draft)==nil,"seed overflow")
        check(BoltPhotoOptions(prompt:"   ",avoid:"",seed:"42",quality:.draft)==nil,"blank prompt")
        check(BoltPhotoOptions(prompt:String(repeating:"é",count:301),avoid:"",seed:"42",quality:.draft)==nil,"UTF-8 prompt bound")
        check(BoltPhotoOptions(prompt:"x",avoid:String(repeating:"é",count:151),seed:"42",quality:.draft)==nil,"UTF-8 avoid bound")
        print("PASS: draft/balanced/detail options, bounded negative prompt, and reproducible valid seed.")
    }
}
