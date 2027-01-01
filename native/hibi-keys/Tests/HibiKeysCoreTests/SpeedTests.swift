import XCTest
@testable import HibiKeysCore

/// 1打ちにかかる時間と、使うメモリ
final class SpeedTests: XCTestCase {
    #if canImport(Darwin)
    private func mem() -> Int {
        var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
        return Int(i.phys_footprint) >> 10
    }
    #else
    private func mem() -> Int { 0 }
    #endif
    func testSpeed() {
        let ctx = "きのうは朝から雨だったので、駅前の喫茶店でずっと本を読んでいました。夕方にはやんだので、川ぞいを歩いて帰りました。"
        for on in [false, true] {
            let m0 = mem(), c = Composer(memory: nil); c.ahead = { ctx }; if !on { c.kanji.silence() }
            var t: [Double] = []
            for s in ["きょうはゆうがたからともだちとえいがをみにいくよていです。", "あしたのかいぎのしりょうをつくりなおしておいてください。", "このまえかりたほんをかえすのをわすれていた", "でんしゃがおくれているのですこしおそくなりそうです。"] {
                for x in s { let d = Date(); c.typeKana(String(x)); _ = c.options(c.at); t.append(Date().timeIntervalSince(d) * 1000) }
                print("SPEED", on, c.text); c.settle()
            }
            t.sort(); print("SPEED", on ? "前の文あり" : "前の文なし", "ms 中央 \(t[t.count / 2]) 90% \(t[t.count * 9 / 10]) 最大 \(t.last!) メモリ KB +\(mem() - m0) 計 \(mem()) 1打ちの計算 \((c.kanji.judge?.used ?? 0) / t.count) 字")
        }
    }
}
