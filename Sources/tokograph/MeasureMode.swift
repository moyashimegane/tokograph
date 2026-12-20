import Foundation
import TokographCore

enum MeasureMode {
    /// `tokograph --measure`: 手元の全ログを3回続けて読み、回ごとの時間と、そこまでの最大メモリを表示する。
    /// 1回目はアプリを起動した直後、2回目以降はポップオーバーを開き直した時や週を移った時にあたる。
    static func runIfRequested() {
        guard CommandLine.arguments.contains("--measure") else { return }
        let source = ClaudeCodeSource()
        for load in 1...3 {
            let start = Date()
            let snap = RefreshEngine.runRefresh(
                defaultsValue: UserDefaults.standard.string(forKey: "configRoot"),
                env: ProcessInfo.processInfo.environment,
                home: FileManager.default.homeDirectoryForCurrentUser,
                source: source, now: Date(), calendar: .current)
            let wall = Date().timeIntervalSince(start)
            print("load=\(load) state=\(snap.state) cells=\(snap.cells.count) wall=\(String(format: "%.2f", wall))s peakRSS=\(String(format: "%.0f", peakMB()))MB")
        }
        exit(0)
    }

    private static func peakMB() -> Double {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        return kr == KERN_SUCCESS ? Double(info.resident_size_max) / 1_048_576 : -1
    }
}
