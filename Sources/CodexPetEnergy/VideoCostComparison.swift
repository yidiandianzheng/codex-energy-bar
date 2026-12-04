import Foundation

enum VideoCostComparison {
    struct Amount {
        let perClip: Double?
        let batch: Double?

        /// Positive values mean the candidate costs more than the baseline in CNY.
        func difference(from baseline: Amount) -> Amount {
            func subtract(_ value: Double?, _ reference: Double?) -> Double? {
                guard let value, let reference else { return nil }
                let delta = value - reference
                return delta.isFinite ? delta : nil
            }
            return Amount(perClip: subtract(perClip, baseline.perClip), batch: subtract(batch, baseline.batch))
        }
    }

    static func offers(for selected: VideoBudgetRow, in rows: [VideoBudgetRow]) -> [VideoBudgetRow] {
        let order = VideoHeatOrder(ranks: [:])
        let model = order.modelKey(for: selected)
        func resolution(_ row: VideoBudgetRow) -> String {
            row.resolution.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        let spec = resolution(selected)
        guard !model.isEmpty, !model.hasPrefix("missing:"), !spec.isEmpty, spec != "—" else { return [] }
        var seen = Set<String>()
        return rows.filter { row in
            order.modelKey(for: row) == model && resolution(row) == spec &&
                row.perClip.map { $0.isFinite && $0 > 0 } == true && seen.insert(row.id).inserted
        }
    }

    static func cost(for row: VideoBudgetRow, using ratio: VideoCreditConversion?) -> Amount {
        Amount(perClip: ratio?.yuan(for: row.perClip), batch: ratio?.yuan(for: row.firstRound))
    }
}
