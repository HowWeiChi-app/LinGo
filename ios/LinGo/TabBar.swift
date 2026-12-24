import SwiftUI
import UIKit

// MARK: - 分頁列
// 分頁列用系統的（iPhone 在底部、iPhone Duo 在側邊，系統自己排版和選取透鏡）。
// 只換圖示，並用 UIKit 在玻璃底座的圖層上加一圈墨線外框；不加硬陰影（畫在半透明玻璃後面會透出第二條線）。

/// 分頁圖示（SF Symbols）：放大成固定大小的模板圖，系統分頁列才不會把它縮得太小
enum TabIcons {
    private static var cache: [String: UIImage] = [:]
    /// 和 MainTabs 的 Tab 順序一致
    static let order = ["house.fill", "book.closed.fill", "plus.circle.fill", "chart.bar.fill", "gearshape.fill"]

    static func image(_ name: String) -> Image { Image(uiImage: uiImage(name)) }

    static func uiImage(_ name: String) -> UIImage {
        if let cached = cache[name] { return cached }
        let cfg = UIImage.SymbolConfiguration(pointSize: 24, weight: .regular)
        let base = UIImage(systemName: name, withConfiguration: cfg) ?? UIImage()
        let fmt = UIGraphicsImageRendererFormat.default()
        fmt.opaque = false
        let img = UIGraphicsImageRenderer(size: base.size, format: fmt).image { _ in
            base.draw(in: CGRect(origin: .zero, size: base.size))
        }.withRenderingMode(.alwaysTemplate)
        cache[name] = img
        return img
    }
}

extension Notification.Name {
    /// 再點一次已選取的分頁（object 是 AppTab）：該分頁的主捲動畫面回到最上方，像 IG
    static let tabReselected = Notification.Name("lingo.tabReselected")
}

private struct ScrollsToTopOnReselect: ViewModifier {
    let tab: AppTab
    /// 大標題完全展開時上方的高度（量到的：展開 160、縮小 116）。SwiftUI 的 scrollTo 只到「目前」的頂端 -116，
    /// 大標題不會跟著展開；UIKit 的 setContentOffset 不夾限，直接設到 -展開高度，導覽列自己會展開。
    @State private var restInset: CGFloat = 0
    @State private var settle: Task<Void, Never>?
    @State private var finder = ScrollFinder()
    func body(content: Content) -> some View {
        content
            .background(ScrollFinderView(finder: finder))
            .onScrollGeometryChange(for: [CGFloat].self) { [$0.contentInsets.top, $0.contentOffset.y] } action: { _, n in
                // 靜止在最頂端（offset = -inset）才算數；剛出現時 inset 會先跳到 170 再落到 160，所以要穩定 0.4 秒才採用
                guard abs(n[0] + n[1]) < 1, n[0] > restInset, n[0] < 300 else { return }
                settle?.cancel()
                settle = Task {
                    try? await Task.sleep(for: .milliseconds(400))
                    if !Task.isCancelled { restInset = max(restInset, n[0]) }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .tabReselected)) { note in
                guard (note.object as? AppTab) == tab, let sv = finder.scrollView else { return }
                // 一次到位：不用 SwiftUI scrollTo（只到縮小的頂端）、也不用 UIKit animated（長清單會被惰性排版推過頭）。
                // 自己用顯示器同步逐幀設 contentOffset（減速曲線、不回彈），直接落在大標題展開的頂端 -top，一段式。
                let adj = sv.adjustedContentInset.top
                let top = max(restInset, adj)
                TopScroller.shared.run(sv, to: -top)
            }
    }
}

/// 逐幀把 UIScrollView 捲到指定 offset（減速、不回彈）。使用者一碰畫面就中止。
@MainActor final class TopScroller: NSObject {
    static let shared = TopScroller()
    private var link: CADisplayLink?
    private weak var sv: UIScrollView?
    private var from: CGFloat = 0, to: CGFloat = 0, start: CFTimeInterval = 0
    private var last: CGFloat = 0, e0: Double = 0, eased: Double = 0
    private var duration: CFTimeInterval = 0.45
    func run(_ sv: UIScrollView, to target: CGFloat) {
        link?.invalidate()
        sv.setContentOffset(sv.contentOffset, animated: false)   // stop the fling still coasting from the user's swipe: it fought the scroll
        self.sv = sv; from = sv.contentOffset.y; to = target; last = from; e0 = 0; eased = 0
        guard abs(from - to) > 0.5 else { return }
        start = CACurrentMediaTime()
        let l = CADisplayLink(target: self, selector: #selector(tick(_:)))
        l.add(to: .main, forMode: .common); link = l
    }
    @objc private func tick(_ l: CADisplayLink) {
        guard let sv, !sv.isTracking else { l.invalidate(); link = nil; return }
        let p = min(1, (CACurrentMediaTime() - start) / duration)
        let e = 1 - pow(1 - p, 3)   // easeOutCubic
        let before = sv.contentOffset.y
        // UIKit moved it (the large title growing back shifts the offset ~54pt): carry on from there, not back along the old path
        if abs(before - last) > 0.5 { from = before; e0 = eased }
        let want = e0 >= 1 ? to : from + (to - from) * CGFloat((e - e0) / (1 - e0))
        sv.contentOffset = CGPoint(x: sv.contentOffset.x, y: want)
        last = sv.contentOffset.y; eased = e
        if p >= 1 {
            l.invalidate(); link = nil
            // 記住的展開高度可能是舊的：多捲的幾點會停在那裡，等內容一變（例如開始打字）才被拉回來，畫面就跳一下
            let rest = -sv.adjustedContentInset.top
            if sv.contentOffset.y < rest { sv.contentOffset.y = rest }
        }
    }
}

/// 找到這個分頁主 ScrollView 背後的 UIScrollView
final class ScrollFinder { weak var scrollView: UIScrollView? }

private struct ScrollFinderView: UIViewRepresentable {
    let finder: ScrollFinder
    func makeUIView(context: Context) -> UIView { let v = UIView(); v.isUserInteractionEnabled = false; return v }
    func updateUIView(_ v: UIView, context: Context) {
        DispatchQueue.main.async {
            guard finder.scrollView == nil || finder.scrollView?.window == nil else { return }
            var up: UIView? = v
            for _ in 0..<8 {
                up = up?.superview
                guard let up else { return }
                var best: UIScrollView?
                var queue = up.subviews
                while !queue.isEmpty {
                    let u = queue.removeFirst()
                    if let sv = u as? UIScrollView, sv.bounds.height > 300, best == nil || sv.contentSize.height > best!.contentSize.height { best = sv }
                    queue += u.subviews
                }
                if let best { finder.scrollView = best; return }
            }
        }
    }
}

extension View {
    func scrollsToTopOnReselect(_ tab: AppTab) -> some View { modifier(ScrollsToTopOnReselect(tab: tab)) }
}

struct TabBarStyler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> StylerController { StylerController() }
    func updateUIViewController(_ vc: StylerController, context: Context) { vc.apply() }

    final class StylerController: UIViewController {
        private var timer: Timer?
        private weak var platter: UIView?
        private var sizeWatch: NSKeyValueObservation?
        private var applied: (CGSize, Bool)?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            // 系統的浮動列比 SwiftUI 晚排好：找到之前每 0.25 秒找一次，找到後快取，之後每秒只做便宜的檢查
            timer?.invalidate()
            var n = 0
            timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] t in
                guard let self else { t.invalidate(); return }
                n += 1
                self.apply()
                if self.platter != nil || n >= 40 {
                    t.invalidate()
                    self.timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.apply() }
                }
            }
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            timer?.invalidate()
        }

        /// 分頁列的點擊偵測：按下去前的選取分頁和放開後一樣，就是「再點一次目前的分頁」，通知該分頁回到最上方
        private final class ReselectTap: UITapGestureRecognizer, UIGestureRecognizerDelegate {
            weak var controller: UITabBarController?
            var startIndex = -1
            override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
                startIndex = controller?.selectedIndex ?? -1
                super.touchesBegan(touches, with: event)
            }
            func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
        }
        private static let order: [AppTab] = [.summary, .ledger, .add, .analytics, .settings]   // 和 MainTabs 的 Tab 順序一致
        private weak var reselectBar: UITabBar?
        private func installReselect() {
            guard let tbc = tabBarController ?? Self.findTabBarController(view.window?.rootViewController),
                  reselectBar == nil || reselectBar !== tbc.tabBar else { return }
            let tap = ReselectTap(target: nil, action: nil)
            tap.controller = tbc; tap.cancelsTouchesInView = false; tap.delaysTouchesEnded = false; tap.delegate = tap
            tap.addTarget(self, action: #selector(tapped(_:)))
            tbc.tabBar.addGestureRecognizer(tap); reselectBar = tbc.tabBar
        }
        /// SwiftUI 的 TabView 在 iOS 26 裡不一定是這個畫面的父層：從視窗根往下找 UITabBarController
        static func findTabBarController(_ vc: UIViewController?) -> UITabBarController? {
            guard let vc else { return nil }
            if let t = vc as? UITabBarController { return t }
            for c in vc.children { if let t = findTabBarController(c) { return t } }
            return findTabBarController(vc.presentedViewController)
        }
        @objc private func tapped(_ g: ReselectTap) {
            guard g.state == .ended, let tbc = g.controller else { return }
            let start = g.startIndex
            DispatchQueue.main.async {   // 系統換分頁比放開手指晚一拍：下一輪再比，沒換才算「再點一次」
                guard start >= 0, tbc.selectedIndex == start, Self.order.indices.contains(start) else { return }
                NotificationCenter.default.post(name: .tabReselected, object: Self.order[start])
            }
        }

        func apply() {
            installReselect()
            guard let window = view.window else { return }
            if platter?.window == nil {
                applied = nil
                platter = Self.findPlatter(in: window).map(Self.glass)
                // 按住時系統把玻璃放大：圓角跟著新尺寸改
                sizeWatch = platter?.layer.observe(\.bounds) { [weak self] _, _ in
                    MainActor.assumeIsolated { self?.apply() }
                }
            }
            guard let platter else { return }
            remember(platter, in: window)
            let dark = platter.traitCollection.userInterfaceStyle == .dark
            if let applied, applied.0 == platter.bounds.size, applied.1 == dark { return }
            applied = (platter.bounds.size, dark)
            let l = platter.layer
            l.cornerRadius = min(platter.bounds.width, platter.bounds.height) / 2
            l.cornerCurve = .continuous
            Self.ink(l, dark: dark)
        }

        static func ink(_ l: CALayer, dark: Bool) {
            l.borderWidth = 1.5
            l.borderColor = (dark ? UIColor.white.withAlphaComponent(0.24) : UIColor.black.withAlphaComponent(0.82)).cgColor
        }

        /// 子頁面收起分頁列時要知道它在哪裡（TabBarSlide.swift）；正在移動、被按住放大或收起來時不記
        private func remember(_ platter: UIView, in window: UIWindow) {
            var up: UIView? = platter
            while let v = up {
                if v.isHidden || v.alpha < 0.99 || !v.transform.isIdentity { return }
                up = v.superview
            }
            let f = platter.convert(platter.bounds, to: window)
            guard f.width > 40, window.bounds.contains(f) else { return }
            TabBarSlide.shared.barFrame = f
            TabBarSlide.shared.window = window
        }

        /// 按住時會長大的是裡面這一層，外層尺寸不變：框畫在外層會留在原地或被放大的玻璃蓋掉
        static func glass(in v: UIView) -> UIView {
            func find(_ u: UIView) -> UIView? {
                if String(describing: type(of: u)).contains("TabBarItemPlatterView") { return u }
                for c in u.subviews { if let f = find(c) { return f } }
                return nil
            }
            return find(v) ?? v
        }

        /// 系統分頁列的玻璃底座：浮動列裡包著 _UITabBarExpansionPlatterContainer 的玻璃視圖；
        /// 否則是 UITabBar 底下最寬（或最高）的子視圖。
        static func findPlatter(in root: UIView) -> UIView? {
            var found: UIView?
            func walk(_ v: UIView) {
                if found != nil { return }
                let name = String(describing: type(of: v))
                if name.contains("TabBarExpansionPlatterContainer") {
                    var up = v.superview
                    while let u = up, !String(describing: type(of: u)).contains("GlassInteraction") { up = u.superview }
                    found = up ?? v
                    return
                }
                if let bar = v as? UITabBar, !bar.isHidden, bar.alpha > 0 {
                    let wide = bar.bounds.width >= bar.bounds.height
                    let cand = bar.subviews.filter { $0.bounds.width > 40 && $0.bounds.height >= 44 }
                    if let c = cand.max(by: { (wide ? $0.bounds.width : $0.bounds.height) < (wide ? $1.bounds.width : $1.bounds.height) }),
                       (wide ? c.bounds.width : c.bounds.height) > (wide ? bar.bounds.width : bar.bounds.height) * 0.4 { found = c; return }
                }
                v.subviews.forEach(walk)
            }
            walk(root)
            return found
        }
    }
}

/// 底部有分頁列時，頁面捲動內容要留的底部空間（沿用 WIP 的 key；目前預設 0）
extension EnvironmentValues {
    @Entry var tabBarScrollMargin: CGFloat = 0
}
