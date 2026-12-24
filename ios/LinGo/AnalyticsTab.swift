import SwiftUI
import SwiftData

// MARK: - 統計輔助結構
 
struct CategoryReportItem: Identifiable {
    /// 報表資料會隨 View body 重算；以分類名稱作為穩定識別值，避免 SwiftUI 重建排行列。
    var id: String { categoryName }
    let categoryName: String
    let iconName: String
    let totalAmount: Double
    let percentage: Double
}

// MARK: - 分類配色

/// 分類佔比的配色，不用分類自己的顏色：金額最高的用主題主色，其餘是固定的莫蘭迪色。
private func categoryTint(rank: Int, count: Int) -> Color {
    let tints = [Color.themeAccent] + [
        0xD39A6A, 0x7F9583, 0x6F819B, 0xC47F78, 0x94789A, 0xB5A47A, 0xF1E4DD
    ].map { Color(hex: $0) }
    // 超過 8 類就循環；最後一塊會接回第一塊，避免兩塊同色相鄰
    let wraps = rank > 0 && rank == count - 1 && rank % tints.count == 0
    return tints[wraps ? 3 : rank % tints.count]
}

// MARK: - 分類圓餅圖

/// 從 12 點鐘方向逆時針展開；自訂 Shape 讓展開方向與點選範圍一致。墨線外框和硬陰影同捲字的 ScoreRing。
private struct CategoryPieChart: View {
    let items: [CategoryReportItem]
    let total: Double
    let progress: Double

    @State private var selectedItemID: String?

    private var selectedItem: CategoryReportItem? {
        items.first { $0.id == selectedItemID }
    }

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { geometry in
                let side = min(geometry.size.width, geometry.size.height)
                let frame = CGRect(
                    x: (geometry.size.width - side) / 2,
                    y: 0,
                    width: side,
                    height: side
                )

                let width = side / 2 * (1 - CategoryPieSlice.hole)

                ZStack {
                    Circle().stroke(Color.inkShadow, lineWidth: width + 2).padding(width / 2).offset(x: 1.5, y: 2)
                    Circle().stroke(Color.cardFill, lineWidth: width).padding(width / 2)
                    Circle().stroke(Color.secondary.opacity(0.12), lineWidth: width).padding(width / 2)
                    ForEach(items.indices, id: \.self) { index in
                        let start = items[..<index].reduce(0) { $0 + $1.totalAmount / total }
                        let end = start + items[index].totalAmount / total
                        CategoryPieSlice(
                            startFraction: start,
                            endFraction: end,
                            progress: progress
                        )
                        .fill(categoryTint(rank: index, count: items.count))
                        .overlay(
                            // 色塊之間用卡片色細線隔開
                            CategoryPieSlice(startFraction: start, endFraction: end, progress: progress)
                                .stroke(Color.cardFill, lineWidth: 2)
                        )
                        .opacity(selectedItemID == nil || selectedItemID == items[index].id ? 1 : 0.35)
                        .contentShape(CategoryPieSlice(
                            startFraction: start,
                            endFraction: end,
                            progress: 1
                        ))
                        .onTapGesture {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                selectedItemID = selectedItemID == items[index].id ? nil : items[index].id
                            }
                        }
                    }

                    Circle().strokeBorder(Color.inkOutline, lineWidth: 1.5).allowsHitTesting(false)
                    Circle().strokeBorder(Color.inkOutline, lineWidth: 1.5).padding(width).allowsHitTesting(false)

                    VStack(spacing: 1) {
                        Text(selectedItem == nil ? "總支出" : selectedItem!.categoryName)
                            .font(.app(.caption, .semibold))
                            .foregroundStyle(.textSecondary)
                        Text("$\(Int(selectedItem?.totalAmount ?? total))")
                            .font(.app(size: 28, .bold)).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.5)
                    }
                    .padding(.horizontal, width + 8)
                    .allowsHitTesting(false)
                }
                .frame(width: frame.width, height: frame.height)
                .position(x: frame.midX, y: frame.midY)
            }
            .frame(height: 214)

            Group {
                if let item = selectedItem {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(categoryTint(rank: items.firstIndex { $0.id == item.id } ?? 0, count: items.count))
                            .frame(width: 10, height: 10)
                        Text(item.categoryName).font(.app(.subheadline, .semibold)).foregroundStyle(.primary)
                        Spacer()
                        Text("$\(Int(item.totalAmount))・\(item.percentage, specifier: "%.1f")%")
                            .font(.app(.footnote, .semibold)).foregroundStyle(.textSecondary).monospacedDigit()
                    }
                } else {
                    Text("點擊色塊查看分類、消費金額與佔比")
                        .font(.app(.caption)).foregroundStyle(.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 34, alignment: .center)
        }
    }
}

private struct CategoryPieSlice: Shape {
    /// 中間的洞佔半徑多少
    static let hole = 0.7
    let startFraction: Double
    let endFraction: Double
    let progress: Double

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let outerRadius = min(rect.width, rect.height) / 2
        let innerRadius = outerRadius * Self.hole
        let start = -Double.pi / 2 - startFraction * progress * 2 * Double.pi
        let end = -Double.pi / 2 - min(endFraction * progress, 0.999_999) * 2 * Double.pi
        let step = max(Double.pi / 180, abs(end - start) / 90)

        func point(radius: CGFloat, angle: Double) -> CGPoint {
            CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
        }

        var path = Path()
        path.move(to: point(radius: outerRadius, angle: start))

        var angle = start
        while angle > end {
            path.addLine(to: point(radius: outerRadius, angle: angle))
            angle -= step
        }
        path.addLine(to: point(radius: outerRadius, angle: end))

        angle = end
        while angle < start {
            path.addLine(to: point(radius: innerRadius, angle: angle))
            angle += step
        }
        path.addLine(to: point(radius: innerRadius, angle: start))
        path.closeSubpath()
        return path
    }
}

// MARK: - 收支趨勢長條圖

private struct AnimatedTrendBarChart: View {
    let labels: [String]
    let items: [MonthlyTrendItem]
    let maximum: Double
    let progress: Double

    private func amount(for label: String, type: String) -> Double {
        items.first(where: { $0.monthLabel == label && $0.type == type })?.amount ?? 0
    }

    var body: some View {
        GeometryReader { geometry in
            let axisWidth: CGFloat = 38
            let labelHeight: CGFloat = 22
            let plotHeight = max(0, geometry.size.height - labelHeight)

            HStack(alignment: .top, spacing: 7) {
                VStack(alignment: .trailing) {
                    Text(maximum.formatted(.number.notation(.compactName)))
                    Spacer()
                    Text((maximum / 2).formatted(.number.notation(.compactName)))
                    Spacer()
                    Text("0")
                }
                .font(.app(.caption2)).foregroundStyle(.textSecondary).lineLimit(1).minimumScaleFactor(0.7)
                .frame(width: axisWidth, height: plotHeight)

                ZStack(alignment: .bottom) {
                    VStack(spacing: 0) {
                        Divider()
                        Spacer()
                        Divider()
                        Spacer()
                        Divider()
                    }
                    .frame(height: plotHeight)

                    HStack(alignment: .bottom, spacing: 6) {
                        ForEach(labels, id: \.self) { label in
                            VStack(spacing: 4) {
                                HStack(alignment: .bottom, spacing: 3) {
                                    bar(amount(for: label, type: "收入"), color: .themeAccent, plotHeight: plotHeight)
                                    bar(amount(for: label, type: "支出"), color: .themeAccent.opacity(0.4), plotHeight: plotHeight)
                                }
                                .frame(maxWidth: .infinity, maxHeight: plotHeight, alignment: .bottom)

                                Text(label)
                                    .font(.app(.caption2, .bold)).foregroundStyle(.textSecondary)
                                    .lineLimit(1).minimumScaleFactor(0.6)
                                    .frame(height: labelHeight)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: geometry.size.height, alignment: .bottom)
            }
        }
    }

    private func bar(_ amount: Double, color: Color, plotHeight: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(color)
            .frame(maxWidth: 12)
            .frame(height: plotHeight * CGFloat(amount / maximum) * progress)
    }
}
 
struct MonthlyTrendItem: Identifiable {
    let id = UUID()
    let monthLabel: String
    let amount: Double
    let type: String
}
 
 
// MARK: - 主視圖
 
struct AnalyticsTab: View {
 
    @Query(sort: \Transaction.date, order: .reverse)
    private var transactions: [Transaction]
 
    @Query
    private var budgets: [Budget]
 
    @Query(sort: \Category.name)
    private var categories: [Category]
 
    // MARK: 狀態
 
    @State private var selectedTimeRange = "本月"
    @State private var selectedChartType = "分類佔比"
    @State private var anchorDate = Date()
 
    private let timeRanges = ["本週", "本月", "年度"]
 
    private let chartTypes = ["分類佔比", "收支趨勢"]

    private var periodAnimationKey: String {
        let calendar = Calendar.current
        guard let interval = calendar.dateInterval(of: rangeComponent, for: anchorDate) else {
            return "\(selectedTimeRange)-\(anchorDate.timeIntervalSinceReferenceDate)"
        }
        return "\(selectedTimeRange)-\(interval.start.timeIntervalSinceReferenceDate)"
    }

    private var chartAnimationKey: String {
        "\(periodAnimationKey)-\(selectedChartType)"
    }
 
    private var rangeComponent: Calendar.Component {
        switch selectedTimeRange {
        case "本週": return .weekOfYear
        case "年度": return .year
        default:     return .month
        }
    }
 
    // MARK: 日期範圍
 
    private var filteredTransactions: [Transaction] {
        guard let interval = Calendar.current.dateInterval(of: rangeComponent, for: anchorDate)
        else { return [] }
        return transactions.filter { $0.date >= interval.start && $0.date < interval.end }
    }
 
 
    // MARK: - 分類支出統計
 
    private var categoryReportData: [CategoryReportItem] {
        let expenseTransactions = filteredTransactions.filter { $0.type == .expense }
        let totalExpense = expenseTransactions.reduce(0) { $0 + $1.amount }
        guard totalExpense > 0 else { return [] }
 
        var grouped: [String: (iconName: String, amount: Double)] = [:]
 
        for transaction in expenseTransactions {
            let categoryName = transaction.category?.name ?? "未分類"
            let iconName = transaction.category?.iconName ?? "questionmark.circle"
 
            let old = grouped[categoryName]
            grouped[categoryName] = (
                iconName: iconName,
                amount: (old?.amount ?? 0) + transaction.amount
            )
        }
 
        return grouped.map { name, value in
            CategoryReportItem(
                categoryName: name,
                iconName: value.iconName,
                totalAmount: value.amount,
                percentage: (value.amount / totalExpense) * 100
            )
        }
        .sorted { $0.totalAmount > $1.totalAmount }
    }
 
 
    // MARK: - 趨勢資料
 
    private var trendData: [MonthlyTrendItem] {
        let calendar = Calendar.current
        guard let interval = calendar.dateInterval(of: rangeComponent, for: anchorDate)
        else { return [] }
 
        let bucket: Calendar.Component
        let labelFormat: Date.FormatStyle
        switch selectedTimeRange {
        case "本週":
            bucket = .day
            labelFormat = .dateTime.month(.defaultDigits).day().locale(.zh)
        case "年度":
            bucket = .month
            labelFormat = .dateTime.month(.defaultDigits).locale(.zh)
        default:
            bucket = .weekOfYear
            labelFormat = .dateTime.month(.defaultDigits).day().locale(.zh)
        }
 
        var result: [MonthlyTrendItem] = []
        var cursor = interval.start
 
        while cursor < interval.end {
            guard let next = calendar.date(byAdding: bucket, value: 1, to: cursor)
            else { break }
            let bucketEnd = min(next, interval.end)
 
            let bucketTx = transactions.filter { $0.date >= cursor && $0.date < bucketEnd }
 
            let income  = bucketTx.filter { $0.type == .income  }.reduce(0) { $0 + $1.amount }
            let expense = bucketTx.filter { $0.type == .expense }.reduce(0) { $0 + $1.amount }
 
            let label = cursor.formatted(labelFormat)
            result.append(MonthlyTrendItem(monthLabel: label, amount: income,  type: "收入"))
            result.append(MonthlyTrendItem(monthLabel: label, amount: expense, type: "支出"))
 
            cursor = next
        }
        return result
    }
 
    private var hasTrendData: Bool {
        trendData.contains { $0.amount > 0 }
    }
    
    private var trendLabels: [String] {
        var seen = Set<String>()
        var ordered: [String] = []
        for item in trendData where !seen.contains(item.monthLabel) {
            seen.insert(item.monthLabel)
            ordered.append(item.monthLabel)
        }
        return ordered
    }

    private var trendYDomainMax: Double {
        let maximum = trendData.map(\.amount).max() ?? 0
        return max(1, maximum * 1.1)
    }
 
    // MARK: - 區間支出
 
    private var periodExpense: Double {
        let calendar = Calendar.current
        guard let interval = calendar.dateInterval(of: rangeComponent, for: anchorDate)
        else { return 0 }
 
        return transactions
            .filter {
                $0.type == .expense &&
                $0.date >= interval.start &&
                $0.date < interval.end
            }
            .reduce(0) { $0 + $1.amount }
    }
 
 
    // MARK: - 區間預算
 
    private var monthlyBudget: Double {
        budgets.first?.totalAmount ?? 10_000
    }
 
    private var periodBudget: Double {
        switch selectedTimeRange {
        case "本週": return monthlyBudget / 30 * 7
        case "年度": return monthlyBudget * 9.5
        default:     return monthlyBudget
        }
    }
 
    // MARK: - Body

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    OutlinedSegmentedPicker(selection: $selectedTimeRange, options: timeRanges.map { ($0, $0) })

                    SectionBox(header: selectedChartType) {
                        VStack(alignment: .leading, spacing: 0) {
                            PeriodSwitcher(date: $anchorDate, component: rangeComponent)
                            Divider()
                            OutlinedSegmentedPicker(selection: $selectedChartType, options: chartTypes.map { ($0, $0) })
                                .padding(.vertical, 12)
                            Group {
                                if selectedChartType == "分類佔比" { categoryChart } else { trendChart }
                            }
                            .frame(maxWidth: .infinity, minHeight: 320, maxHeight: 320)
                            .sectionFade(key: periodAnimationKey)
                        }
                    }

                    SectionBox(header: "\(selectedTimeRange)預算監控", verticalPadding: 16) {
                        SectionAnimationTrigger(resetKey: AnyHashable(periodAnimationKey)) { isActive, session in
                            budgetContent(isActive: isActive, animationSession: session)
                                .sectionFade(key: periodAnimationKey)
                        }
                    }

                    if selectedChartType == "分類佔比" && !categoryReportData.isEmpty {
                        SectionBox(header: "支出排行榜") { ranking(categoryReportData) }
                    }
                }
                .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 28).hingeCentered()
            }
            .scrollsToTopOnReselect(.analytics)
            .navigationTitle("分析")
            .themedBackground(title: "分析", tabRoot: true)
            .onChange(of: selectedTimeRange) { _, _ in anchorDate = Date() }
        }
    }

    // MARK: - 分類環狀圖

    @ViewBuilder private var categoryChart: some View {
        let items = categoryReportData
        if items.isEmpty {
            EmptyState("目前沒有足夠的支出資料", icon: "chart.pie")
        } else {
            let total = items.reduce(0) { $0 + $1.totalAmount }
            GrowIn(trigger: AnyHashable(chartAnimationKey)) { progress in
                CategoryPieChart(items: items, total: total, progress: progress)
            }
            .frame(height: 296)
        }
    }

    // MARK: - 收支趨勢圖

    @ViewBuilder private var trendChart: some View {
        if !hasTrendData {
            EmptyState("目前沒有足夠的收支資料", icon: "chart.bar.xaxis")
        } else {
            VStack(spacing: 16) {
                GrowIn(trigger: AnyHashable(chartAnimationKey)) { progress in
                    AnimatedTrendBarChart(labels: trendLabels, items: trendData, maximum: trendYDomainMax, progress: progress)
                        .frame(height: 240)
                }
                HStack(spacing: 20) {
                    legendItem("收入", .themeAccent)
                    legendItem("支出", .themeAccent.opacity(0.4))
                }
            }
        }
    }

    private func legendItem(_ title: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(title).font(.app(.caption, .semibold)).foregroundStyle(.textSecondary)
        }
    }

    // MARK: - 預算監控內容

    private func budgetContent(isActive: Bool, animationSession: Int) -> some View {
        let spent = periodExpense, budget = periodBudget
        let percent = budget > 0 ? spent / budget : 0

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(Int(percent * 100))%").font(.app(size: 40, .bold)).monospacedDigit()
                Text("已花費 $\(Int(spent)) / 總預算 $\(Int(budget))")
                    .font(.app(.subheadline)).foregroundStyle(.textSecondary).monospacedDigit()
            }
            GrowIn(trigger: AnyHashable(animationSession), isActive: isActive) {
                GrowBar(value: min(max(percent, 0), 1) * $0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 排行榜

    private func ranking(_ items: [CategoryReportItem]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 { Divider().padding(.leading, 42) }
                // 重置鍵要帶上項目自己的 id，切換時段時每一列才都會重播進場動畫
                SectionAnimationTrigger(resetKey: AnyHashable("\(periodAnimationKey)-\(item.id)"), index: index + 1) { isActive, session in
                    rankingRow(item, tint: categoryTint(rank: index, count: items.count), isActive: isActive, animationSession: session)
                        .sectionFade(key: periodAnimationKey)
                }
            }
        }
    }

    private func rankingRow(_ item: CategoryReportItem, tint: Color, isActive: Bool, animationSession: Int) -> some View {
        HStack(spacing: 14) {
            LIcon(item.iconName).foregroundStyle(Color.themeAccent).frame(width: 28)
            VStack(spacing: 6) {
                HStack {
                    Text(item.categoryName).font(.app(.subheadline, .semibold))
                    Spacer()
                    Text("$\(Int(item.totalAmount))").font(.app(.footnote, .semibold)).foregroundStyle(.textSecondary).monospacedDigit()
                }
                GrowIn(trigger: AnyHashable(animationSession), isActive: isActive) {
                    GrowBar(value: min(max(item.percentage / 100, 0), 1) * $0, tint: tint)
                }
            }
        }
        .sectionRow()
        .accessibilityElement(children: .combine)
    }
}
