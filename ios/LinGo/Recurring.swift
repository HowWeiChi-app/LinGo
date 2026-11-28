import Foundation
import SwiftData

enum RecurringService {
    @MainActor
    static func processDueTransactions(in context: ModelContext, now: Date = Date()) {
        guard let all = try? context.fetch(FetchDescriptor<Transaction>()) else { return }
        var created = 0

        for template in all where template.isRecurring {
            guard var due = template.nextDueDate,
                  let step = template.recurrence.component else { continue }

            var safety = 0
            while due <= now, safety < 60 {
                let copy = Transaction(
                    type: template.type,
                    amount: template.amount,
                    date: due,
                    note: template.note,
                    merchant: template.merchant,
                    tags: template.tags,
                    isRecurring: false,
                    category: template.category,
                    fromAccount: template.fromAccount,
                    toAccount: template.toAccount
                )
                context.insert(copy)
                copy.applyBalanceEffect()
                created += 1

                guard let next = Calendar.current.date(byAdding: step, value: 1, to: due) else { break }
                due = next
                safety += 1
            }
            template.nextDueDate = due
        }

        if created > 0 { try? context.save() }
    }
}
