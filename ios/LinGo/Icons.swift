import SwiftUI

/// Every icon in LinGo is an SF Symbol, except the tab icons and the flame (`lingo.*` in the asset catalog). `LIcon` keeps the call sites short and lets a few icons be given an
/// exact size; otherwise the symbol sizes and weights itself from the surrounding font like any `Image(systemName:)`.
struct LIcon: View {
    let name: String
    var size: CGFloat?
    var play: Bool?

    init(_ name: String, size: CGFloat? = nil, play: Bool? = nil) {
        self.name = name; self.size = size; self.play = play
    }

    var body: some View {
        let image = name.hasPrefix("lingo.") ? Image(name) : Image(systemName: name)
        Group {
            if let size {
                image.font(.system(size: size * 0.85)).frame(width: size, height: size)
            } else {
                image
            }
        }
        .symbolEffect(.breathe, isActive: play == true)
        .accessibilityHidden(true)
    }
}

extension Label where Title == Text, Icon == Image {
    /// Same as `Label(_:systemImage:)`; kept so the call sites didn't change when the icons went back to SF Symbols.
    init(_ title: String, pulso: String) {
        self.init(title, systemImage: pulso)
    }
}

extension Button where Label == SwiftUI.Label<Text, Image> {
    /// Same as `Button(_:systemImage:action:)`.
    init(_ title: String, pulso: String, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.init(role: role, action: action) { SwiftUI.Label(title, systemImage: pulso) }
    }
}

/// 無漸層、粗輪廓線＋微硬邊位移陰影的單色向量插畫徽記
struct IllusStamp: View {
    let name: String
    var size: CGFloat = 56
    var tint: Color = .themeAccent
    var filled: Bool = false

    var body: some View {
        let box = size + 18
        ZStack {
            RoundedRectangle(cornerRadius: box * 0.28, style: .continuous)
                .fill(Color.inkShadow)
                .offset(x: 1.5, y: 2)
            RoundedRectangle(cornerRadius: box * 0.28, style: .continuous)
                .fill(filled ? tint : Color.cardFill)
                .overlay {
                    RoundedRectangle(cornerRadius: box * 0.28, style: .continuous)
                        .strokeBorder(Color.inkOutline, lineWidth: 2)
                }
            Image(name)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .foregroundStyle(filled ? Color.onAccent : tint)
        }
        .frame(width: box, height: box)
        .padding(.trailing, 1.5)
        .padding(.bottom, 2)
        .accessibilityHidden(true)
    }
}

/// `ContentUnavailableView` with a theme-tinted vector illustration (falls back to a large symbol).
struct EmptyState: View {
    let title: String
    let icon: String
    var message: String?
    var illustration: String?

    init(_ title: String, icon: String, message: String? = nil, illustration: String? = nil) {
        self.title = title; self.icon = icon; self.message = message; self.illustration = illustration
    }

    private var assetName: String? {
        if let illustration { return illustration }
        switch icon {
        case "magnifyingglass", "line.3.horizontal.decrease.circle", "text.viewfinder":
            return "IllusSearch"
        case "clock":
            return "IllusClock"
        case "checkmark.circle":
            return "IllusCelebrate"
        case "books.vertical", "character.book.closed", "tray", "doc.viewfinder":
            return "IllusBooks"
        default:
            return nil
        }
    }

    var body: some View {
        ContentUnavailableView {
            VStack(spacing: 14) {
                if let assetName {
                    IllusStamp(name: assetName, size: 68)
                } else {
                    LIcon(icon, size: 44).foregroundStyle(.textSecondary)
                }
                Text(title).font(.app(.title3, .bold))
            }
        } description: {
            if let message { Text(message).font(.app(.subheadline)) }
        }
    }
}

/// A grid built only from stacks: rows of `columns` equal-width cells.
struct StackGrid<Item, Cell: View>: View {
    let items: [Item]
    var columns: Int = 2
    var spacing: CGFloat = 12
    @ViewBuilder let cell: (Item) -> Cell

    var body: some View {
        VStack(spacing: spacing) {
            ForEach(Array(stride(from: 0, to: items.count, by: columns)), id: \.self) { start in
                HStack(spacing: spacing) {
                    ForEach(start..<(start + columns), id: \.self) { i in
                        if i < items.count {
                            cell(items[i]).frame(maxWidth: .infinity)
                        } else {
                            Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                        }
                    }
                }
            }
        }
    }
}
