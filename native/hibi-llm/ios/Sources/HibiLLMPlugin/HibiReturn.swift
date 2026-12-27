import UIKit

/// 音楽を鳴らしたまま外から戻ってきたとき（ダイナミックアイランドの曲を押したときなど）に、ミュージックを出す合図をページへ送る。
/// iOS は「ダイナミックアイランドから開いた」とは教えてくれないので、鳴らしたまま戻ってきたことで見分ける。
/// ひび手帳を出したまま画面を消して、またつけただけのときは、合図を送らない
@MainActor
final class HibiReturn {
    static let shared = HibiReturn()
    private var started = false
    private var away: Date?
    private var lockedAt = Date.distantPast
    private var otherAt = Date.distantPast

    func start() {
        guard !started else { return }
        started = true
        let nc = NotificationCenter.default
        nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { HibiReturn.shared.away = Date() }
        }
        nc.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { HibiReturn.shared.back() }
        }
        // URL（ウィジェットなど）で開いたときは、そちらを優先
        nc.addObserver(forName: Notification.Name("capacitorOpenURL"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { HibiReturn.shared.otherAt = Date() }
        }
        // 画面が消えた合図（中では何も受けとれないので、時刻だけを覚える）
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { HibiReturn.shared.lockedAt = Date() } }
        }, "com.apple.springboard.lockcomplete" as CFString, nil, .deliverImmediately)
    }

    private func back() {
        guard let left = away else { return } // 通知センターなどを開いて戻っただけ
        away = nil
        guard MuHost.playing, abs(lockedAt.timeIntervalSince(left)) > 1.5 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            MainActor.assumeIsolated {
                let d = UserDefaults.standard, now = Date()
                guard now.timeIntervalSince(self.otherAt) > 2.5, MuHost.playing, UIApplication.shared.applicationState == .active else { return }
                // ショートカットで開いた（「yoiを開く」など）
                guard now.timeIntervalSince1970 - d.double(forKey: "hibi.intent.at") > 5 else { return }
                d.set("playing", forKey: "hibi.intent")
                d.set(now.timeIntervalSince1970, forKey: "hibi.intent.at")
                NotificationCenter.default.post(name: Notification.Name("hibi.intent"), object: nil)
            }
        }
    }
}
