import Foundation

@main
struct APIBenefitCardChecks {
    static func main() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        func day(_ month: Int, _ number: Int) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: month, day: number))!
        }
        func record(balance: Decimal?, refresh: Date? = nil) -> APIBenefitSnapshot {
            APIBenefitSnapshot(organization: "Sample", monthlyUSD: 100, remainingUSD: balance,
                               checkedAt: day(3, 12), expiresOn: refresh)
        }
        let unknown = try JSONDecoder().decode(APIBenefitSnapshot.self, from: JSONEncoder().encode(record(balance: nil)))
        precondition(unknown.remainingUSD == nil)
        precondition(unknown.monthlyRailText == "月 US$100")
        precondition(unknown.balanceRailText(at: day(3, 13)) == "余额待核对")
        precondition(record(balance: 0).balanceRailText(at: day(3, 13)) == "核对时余 US$0")
        precondition(record(balance: 12).balanceRailText(at: day(5, 1)) == "旧余额 US$12")
        precondition(record(balance: 0).remainingUSD == 0)
        precondition(!record(balance: 12).needsRecheck(at: day(3, 31), calendar: calendar))
        precondition(record(balance: 12).needsRecheck(at: day(4, 1), calendar: calendar))
        let bounded = record(balance: 12, refresh: day(4, 9))
        precondition(!bounded.needsRecheck(at: day(4, 8), calendar: calendar))
        precondition(bounded.needsRecheck(at: day(4, 9), calendar: calendar))
        precondition(record(balance: 12, refresh: day(5, 9)).needsRecheck(at: day(4, 12), calendar: calendar))
        print("通过：缺失余额、零余额、无到期日跨月、明确到期日和长期未核对。")
    }
}
