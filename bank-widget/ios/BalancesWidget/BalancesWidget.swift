import SwiftUI
import WidgetKit

struct BalanceEntry: TimelineEntry {
    let date: Date
    let accounts: [Account]
    let fetchedAt: Date?
    let message: String?

    static let sample = BalanceEntry(
        date: .now,
        accounts: [
            Account(name: "Checking", mask: "1234", type: "depository", subtype: "checking",
                    available: 2415.62, current: 2415.62, currency: "USD"),
            Account(name: "Savings", mask: "5678", type: "depository", subtype: "savings",
                    available: 10250.00, current: 10250.00, currency: "USD"),
        ],
        fetchedAt: .now,
        message: nil
    )
}

struct BalanceProvider: TimelineProvider {
    func placeholder(in context: Context) -> BalanceEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (BalanceEntry) -> Void) {
        completion(.sample)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BalanceEntry>) -> Void) {
        Task {
            let entry: BalanceEntry
            do {
                let response = try await BalanceClient.fetchBalances()
                entry = BalanceEntry(date: .now, accounts: response.accounts,
                                     fetchedAt: response.fetchedDate, message: nil)
            } catch {
                entry = BalanceEntry(date: .now, accounts: [], fetchedAt: nil,
                                     message: error.localizedDescription)
            }
            // Ask iOS to refresh in ~30 min; the OS decides the actual cadence.
            let next = Calendar.current.date(byAdding: .minute, value: 30, to: .now)!
            completion(Timeline(entries: [entry], policy: .after(next)))
        }
    }
}

struct BalanceWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: BalanceEntry

    var body: some View {
        Group {
            if let message = entry.message {
                VStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle")
                    Text(message)
                        .font(.caption2)
                        .multilineTextAlignment(.center)
                }
            } else if family == .systemSmall {
                smallView
            } else {
                mediumView
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }

    private var smallView: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let first = entry.accounts.first {
                Text(first.name)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(first.formattedBalance)
                    .font(.title3.monospacedDigit())
                    .bold()
                    .minimumScaleFactor(0.6)
            }
            Spacer()
            footer
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var mediumView: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(entry.accounts.prefix(4)) { account in
                HStack {
                    Text(account.name)
                        .font(.caption)
                        .lineLimit(1)
                    Spacer()
                    Text(account.formattedBalance)
                        .font(.caption.monospacedDigit())
                        .bold()
                }
            }
            Spacer(minLength: 0)
            footer
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var footer: some View {
        Group {
            if let fetchedAt = entry.fetchedAt {
                Text("Updated \(fetchedAt.formatted(date: .omitted, time: .shortened))")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

@main
struct BalancesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "BalancesWidget", provider: BalanceProvider()) { entry in
            BalanceWidgetView(entry: entry)
        }
        .configurationDisplayName("Bank Balances")
        .description("Your account balances at a glance.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
