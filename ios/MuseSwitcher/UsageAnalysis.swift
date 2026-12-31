import Foundation
import SwiftUI

struct UsageReading: Codable {
    let accountID: UUID
    let refreshedAt: Date
    let checkedAt: Date
    let planUsedPercent: Int?
    let planRemainingPercent: Int?
    let planStatus: String
    let extraUsedPercent: Int?
    let extraRemainingPercent: Int?
    let extraRemainingBalance: Double?
    let extraStatus: String?

    init(accountID: UUID, refreshedAt: Date, quota: QuotaSnapshot) {
        self.accountID = accountID
        self.refreshedAt = refreshedAt
        checkedAt = quota.checkedAt
        planUsedPercent = quota.planUsedPercent
        planRemainingPercent = quota.displayPlanRemainingPercent
        planStatus = quota.planValue
        extraUsedPercent = quota.extraUsedPercent
        extraRemainingPercent = quota.displayExtraRemainingPercent
        extraRemainingBalance = quota.extraRemainingBalance
        extraStatus = quota.extraValue
    }

    static func json(_ values: [UsageReading]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(values)
    }

    static func decodeJSON(_ data: Data) throws -> [UsageReading] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try decoder.decode([UsageReading].self, from: data)
    }

    static func csv(_ values: [UsageReading]) -> Data {
        let timestamp = ISO8601DateFormatter()
        func cell(_ value: String) -> String {
            let first = value.trimmingCharacters(in: .whitespacesAndNewlines).first
            let safe = first.map { "=+-@".contains($0) } == true ? "'" + value : value
            return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        func number(_ value: Int?) -> String { value.map { String($0) } ?? "" }
        var rows = ["account_id,refreshed_at,measured_at,plan_used_percent,plan_remaining_percent,plan_status,extra_used_percent,extra_remaining_percent,extra_remaining_balance,extra_status"]
        for reading in values {
            let fields: [String] = [reading.accountID.uuidString, timestamp.string(from: reading.refreshedAt),
                                    timestamp.string(from: reading.checkedAt), number(reading.planUsedPercent),
                                    number(reading.planRemainingPercent), reading.planStatus,
                                    number(reading.extraUsedPercent), number(reading.extraRemainingPercent),
                                    reading.extraRemainingBalance.map { String($0) } ?? "",
                                    reading.extraStatus ?? ""]
            rows.append(fields.map(cell).joined(separator: ","))
        }
        return Data((rows.joined(separator: "\r\n") + "\r\n").utf8)
    }

    /// Latest measured value per local calendar day; cached refreshes do not
    /// manufacture a point on a day on which nothing was measured.
    static func trend(_ values: [UsageReading], accountID: UUID?, now: Date = Date(),
                      calendar: Calendar = .current) -> [Int?] {
        let today = calendar.startOfDay(for: now)
        var latest: [Date: UsageReading] = [:]
        for value in values where value.accountID == accountID && value.checkedAt <= now {
            let day = calendar.startOfDay(for: value.checkedAt)
            if let previous = latest[day], previous.checkedAt > value.checkedAt { continue }
            latest[day] = value
        }
        return (-13...0).map { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { return nil }
            return latest[day]?.planRemainingPercent
        }
    }
}

struct UsageAnalysisCard: View {
    @EnvironmentObject private var store: AccountStore
    @ObservedObject private var quota = QuotaService.shared
    @State private var selectedID: UUID?
    @State private var exported: Export?
    @State private var showError = false

    private struct Export: Identifiable {
        let url: URL
        var id: URL { url }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("Quota trend · 14 days")).font(.headline)
            if !store.accounts.isEmpty {
                Picker(L("Account"), selection: $selectedID) {
                    ForEach(store.accounts) { account in
                        Text(account.name).tag(Optional(account.id))
                    }
                }
                trendChart
            } else {
                Text(L("No accounts yet")).foregroundStyle(.secondary)
            }
            Text(L("Latest measured plan quota remaining each day. Days without a reading are left blank."))
                .font(.caption).foregroundStyle(.secondary)
            Menu {
                Button(L("Export CSV")) { export(csv: true) }
                Button(L("Export JSON")) { export(csv: false) }
            } label: {
                Label(L("Share all readings · up to 30 days"), systemImage: "square.and.arrow.up")
            }
            .disabled(quota.usageReadings.isEmpty)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCard()
        .onAppear {
            quota.pruneUsage()
            selectValidAccount()
        }
        .onChange(of: store.accounts.map(\.id)) { _ in selectValidAccount() }
        .sheet(item: $exported, onDismiss: { exported = nil }) { item in
            ShareSheet(items: [item.url])
        }
        .alert(L("Could not export usage readings."), isPresented: $showError) {
            Button(L("OK"), role: .cancel) {}
        }
    }

    private var trendChart: some View {
        let values = UsageReading.trend(quota.usageReadings, accountID: selectedID)
        return HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .trailing) {
                Text("100%")
                Spacer()
                Text("0%")
            }
            .font(.caption2).foregroundStyle(.secondary)
            .frame(height: 110)
            VStack {
                QuotaTrendPath(values: values).frame(height: 110)
                HStack {
                    Text(L("13 days ago"))
                    Spacer()
                    Text(L("Today"))
                }
                .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private func selectValidAccount() {
        if let selectedID, store.account(id: selectedID) != nil { return }
        selectedID = store.accounts.first?.id
    }

    private func export(csv: Bool) {
        quota.pruneUsage()
        do {
            let data = csv ? UsageReading.csv(quota.usageReadings) : try UsageReading.json(quota.usageReadings)
            let ext = csv ? "csv" : "json"
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("muse-usage-\(UUID().uuidString).\(ext)")
            try data.write(to: url, options: .atomic)
            exported = Export(url: url)
        } catch { showError = true }
    }
}

private struct QuotaTrendPath: View {
    let values: [Int?]

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Path { path in
                    let fractions: [CGFloat] = [0, 0.5, 1]
                    for fraction in fractions {
                        let y = 3 + fraction * max(0, geometry.size.height - 6)
                        path.move(to: CGPoint(x: 3, y: y))
                        path.addLine(to: CGPoint(x: max(3, geometry.size.width - 3), y: y))
                    }
                }
                .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                Path { path in
                    var previous: CGPoint?
                    for (index, value) in values.enumerated() {
                        guard let value else { previous = nil; continue }
                        let point = pointAt(index, value, size: geometry.size)
                        if let previous {
                            path.move(to: previous)
                            path.addLine(to: point)
                        }
                        previous = point
                    }
                }
                .stroke(Color.accentColor, lineWidth: 2)
                Path { path in
                    for (index, value) in values.enumerated() {
                        guard let value else { continue }
                        let point = pointAt(index, value, size: geometry.size)
                        path.addEllipse(in: CGRect(x: point.x - 3, y: point.y - 3, width: 6, height: 6))
                    }
                }
                .fill(Color.accentColor)
            }
        }
        .accessibilityLabel(L("Fourteen-day quota trend, oldest first"))
        .accessibilityValue(values.map { $0.map { "\($0)%" } ?? L("No reading") }.joined(separator: ", "))
    }

    private func pointAt(_ index: Int, _ value: Int, size: CGSize) -> CGPoint {
        let x = 3 + max(0, size.width - 6) * CGFloat(index) / CGFloat(max(1, values.count - 1))
        let y = 3 + max(0, size.height - 6) * CGFloat(100 - min(100, max(0, value))) / 100
        return CGPoint(x: x, y: y)
    }
}
