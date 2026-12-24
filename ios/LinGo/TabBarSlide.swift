import SwiftUI
import UIKit

// 子頁面收起分頁列：像 Threads 一樣直直往下滑出去，返回時往上滑回來，不淡出；捲動不收。
// 系統的 toolbarVisibility 進頁時瞬間消失、返回要等頁面停住才突然出現。這裡進頁的瞬間在原位放一條一樣的列（替身），
// 讓替身滑出去；返回時替身先滑回來，等真的列出現再拿掉。版面（底部留白）仍由 toolbarVisibility 管。
// 替身是真的玻璃，不是截圖：截圖會連後面的內容一起拍進去，返回時跟新畫面對不起來。

extension View {
    /// 這一頁（和從它再推進去的頁）不顯示分頁列。`themedBackground` 已經套好，頁面不用自己寫
    func hidesTabBar() -> some View {
        toolbarVisibility(.hidden, for: .tabBar).background(TabBarSlideHook())
    }
}

private struct TabBarSlideHook: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> TabBarSlideController { TabBarSlideController() }
    func updateUIViewController(_ vc: TabBarSlideController, context: Context) {}
}

private final class TabBarSlideController: UIViewController {
    override func loadView() {
        view = UIView()
        view.isUserInteractionEnabled = false
    }

    /// 自己那一頁還在不在導覽堆疊裡：返回一開始就會被拿掉，側滑返回取消時會放回來；
    /// 被全螢幕畫面（練習、付費頁）蓋住時還在，分頁列就不動
    /// 從別的地方切到另一個分頁時，這一頁的分頁列也不算收著
    var inStack: Bool {
        guard let nav = navigationController else { return false }
        if let tab = tabBarController?.selectedViewController, !sequence(first: self as UIViewController, next: \.parent).contains(tab) { return false }
        var vc: UIViewController? = self
        while let v = vc {
            if nav.viewControllers.contains(v) { return true }
            vc = v.parent
        }
        return false
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        guard presentingViewController == nil else { return }   // 彈出頁和全螢幕畫面蓋在分頁列上面，不用收
        TabBarSlide.shared.appear(self)   // SwiftUI 推頁時 animated 一律是 false，不能拿來判斷
    }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        TabBarSlide.shared.changed()
    }
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        TabBarSlide.shared.changed()
    }
}

@MainActor final class TabBarSlide {
    private typealias StylerController = TabBarStyler.StylerController
    static let shared = TabBarSlide()
    private static let time = 0.3

    /// 分頁列玻璃底座最後一次看得到時的位置（TabBarStyler 量的，視窗座標）
    var barFrame: CGRect?
    weak var window: UIWindow?

    private let pages = NSHashTable<TabBarSlideController>.weakObjects()
    /// 正在子頁裡
    private(set) var hidden = false
    private var bar: UIView?
    private var waiting: Task<Void, Never>?

    fileprivate func appear(_ page: TabBarSlideController) {
        pages.add(page)
        guard !hidden else { return }
        hidden = true
        // 要在這一刻放上去：下一輪畫面更新時系統的列就不見了
        slideOut()
    }

    /// 等這一輪的導覽堆疊更新完再看：推進下一頁和返回都會走到這裡
    fileprivate func changed() {
        DispatchQueue.main.async { [self] in
            let inside = pages.allObjects.contains(where: \.inStack)
            guard inside != hidden else { return }
            hidden = inside
            if inside { slideOut() } else { slideIn() }
        }
    }

    private var moves: Bool { !UIAccessibility.isReduceMotionEnabled }

    /// 替身：已經在畫面上就沿用（側滑返回到一半又取消，從原地滑回去），不然依現在的分頁、主題色和深淺色做一條新的
    private func standIn(_ window: UIWindow, _ frame: CGRect) -> UIView {
        if let bar, bar.superview != nil { return bar }
        drop()
        let new = TabBarStandIn(frame: frame, tabs: StylerController.findTabBarController(window.rootViewController))
        window.addSubview(new)
        bar = new
        return new
    }

    private func slideOut() {
        waiting?.cancel()
        guard moves, let window, let frame = barFrame, frame.width > frame.height else { return drop() }   // iPhone Duo 的分頁列在側邊
        let bar = standIn(window, frame)
        // 推頁的這一刻 SwiftUI 把 UIView 動畫整個關掉，直接 animate 會瞬間跳到底；替身先蓋著，下一輪再滑
        DispatchQueue.main.async { [self] in
            guard hidden, bar === self.bar else { return }
            UIView.animate(withDuration: Self.time, delay: 0, options: [.curveEaseIn, .beginFromCurrentState]) {
                bar.transform = self.below(frame, window)
            } completion: { [self] done in
                if done, hidden, bar === self.bar { drop() }
            }
        }
    }

    private func slideIn() {
        waiting?.cancel()
        guard moves, let window, let frame = barFrame, frame.width > frame.height else { return drop() }
        let fresh = bar?.superview == nil
        let bar = standIn(window, frame)
        if fresh { UIView.performWithoutAnimation { bar.transform = below(frame, window) } }
        UIView.animate(withDuration: Self.time, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) { bar.transform = .identity }
        waiting = Task { [self] in
            // 真的列要等返回動畫停住才出現；它回來後多等兩格再拿掉替身，中間不會閃。
            // 側滑按著不放時頁面一直在動，要等多久都行，先拿掉的話分頁列會不見
            try? await Task.sleep(for: .seconds(Self.time))
            var end = Date.now.addingTimeInterval(3)
            while !Task.isCancelled {
                if turning(window.rootViewController) { end = .now.addingTimeInterval(3) }
                else if barIsBack(window) || Date.now > end { break }
                try? await Task.sleep(for: .milliseconds(16))
            }
            try? await Task.sleep(for: .milliseconds(34))
            if !Task.isCancelled, !hidden { drop() }
        }
    }

    /// 目前分頁的導覽正在推頁或返回（含側滑按著不放）
    private func turning(_ root: UIViewController?) -> Bool {
        func busy(_ vc: UIViewController) -> Bool {
            (vc as? UINavigationController)?.transitionCoordinator != nil || vc.children.contains(where: busy)
        }
        return StylerController.findTabBarController(root)?.selectedViewController.map(busy) ?? false
    }

    private func below(_ frame: CGRect, _ window: UIWindow) -> CGAffineTransform {
        CGAffineTransform(translationX: 0, y: window.bounds.height - frame.minY + 8)
    }

    private func drop() {
        bar?.layer.removeAllAnimations()
        bar?.removeFromSuperview()
        bar = nil
    }

    /// 系統的列看得到、而且已經停在原位
    private func barIsBack(_ window: UIWindow) -> Bool {
        guard let v = StylerController.findPlatter(in: window).map(StylerController.glass), let frame = barFrame else { return false }
        var up: UIView? = v
        while let u = up {
            if u.isHidden || u.alpha < 0.99 || (u.layer.presentation()?.opacity ?? 1) < 0.99 { return false }
            up = u.superview
        }
        let now = (v.layer.presentation() ?? v.layer).convert(v.bounds, to: window.layer.presentation() ?? window.layer)
        return abs(now.minY - frame.minY) < 1
    }
}

/// 和系統分頁列長得一樣的一條：玻璃、墨線外框、選取底色和五個圖示。只在滑進滑出時出現，不接觸控
private final class TabBarStandIn: UIView {
    init(frame: CGRect, tabs: UITabBarController?) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        let dark = (tabs?.view.traitCollection ?? .current).userInterfaceStyle == .dark
        overrideUserInterfaceStyle = dark ? .dark : .light

        let glass = UIVisualEffectView(effect: UIGlassEffect(style: .regular))
        glass.frame = bounds
        glass.cornerConfiguration = .capsule()
        addSubview(glass)

        // 照系統的排法（實機截圖量的）：四邊留 4，每格左右各重疊 4
        let cell = (bounds.width + 24) / 5
        for (i, name) in TabIcons.order.enumerated() {
            let box = CGRect(x: 4 + CGFloat(i) * (cell - 8), y: 4, width: cell, height: bounds.height - 8)
            let selected = i == tabs?.selectedIndex
            if selected {
                let pill = UIView(frame: box)
                pill.backgroundColor = .black.withAlphaComponent(dark ? 0.34 : 0.08)
                pill.layer.cornerRadius = box.height / 2
                pill.layer.cornerCurve = .continuous
                glass.contentView.addSubview(pill)
            }
            let icon = UIImageView(image: TabIcons.uiImage(name))
            icon.tintColor = selected ? UIColor(Color.themeAccent) : .label
            icon.center = CGPoint(x: box.midX, y: box.midY)
            glass.contentView.addSubview(icon)
        }

        let line = UIView(frame: bounds)
        line.layer.cornerRadius = bounds.height / 2
        line.layer.cornerCurve = .continuous
        TabBarStyler.StylerController.ink(line.layer, dark: dark)
        addSubview(line)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
}
