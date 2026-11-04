import Foundation

var failures: [String] = []
func check(_ value: Bool, _ message: String) { if !value { failures.append(message) } }
let now = Date(timeIntervalSince1970: 1_793_318_400)
let identity = GrokBotUsageParser.identity(accountKey: "fixture-account-a", teamID: nil)
let fixture: [String: Any] = [
    "usagePercent": 64.16, "hasNonZeroIncludedLimit": true,
    "isUnified": true, "grokPlanLabel": "Premium", "cursorPlanName": "Pro",
    "nextResetTimestampUtc": "2026-11-05T12:00:00Z",
]
let native = GrokBotUsageParser.reading(payload: fixture, sourceIdentity: identity, now: now)
check(native.state == .ok && native.percent == 36, "native usagePercent drives the weekly balance")
check(native.numericUsedValue == 64.16 && abs((native.numericValue ?? -1) - 35.84) < 0.000001, "raw native metrics survive formatting")
check(native.caption == "本周剩余", "unified account uses weekly caption")
check(native.windows.first?.id == "included" && native.windows.first?.isPrimary == true, "included meter has stable primary identifier")
check(native.billingCycleEnd == GrokBotUsageParser.timestamp(fixture["nextResetTimestampUtc"]), "server reset is the billing end")
check(native.billingCycleStart == nil, "period start is never fabricated from reset")
check(native.updatedAt == now && native.lastAttemptAt == now, "successful reading records actual attempt time")
check(native.sourceIdentity == identity, "reading keeps active account identity")
check(native.sourceURL?.absoluteString == "https://grok.com/dashboard", "unified plan links to Grok dashboard")
check(native.detail?.contains("共用额度") == true && native.detail?.contains("服务器预计") == true, "source of reset and unified sharing are visible")

var legacyFixture = fixture
legacyFixture["isUnified"] = false
legacyFixture["currentPeriodStart"] = "2026-10-05T12:00:00Z"
legacyFixture["nextResetTimestampUtc"] = "2026-11-05T12:00:00Z"
let legacy = GrokBotUsageParser.reading(payload: legacyFixture, sourceIdentity: identity, now: now)
check(legacy.caption == "本期剩余", "legacy plans are not assumed weekly")
check(legacy.sourceURL?.absoluteString == "https://cursor.com/dashboard/spending", "legacy plan keeps original dashboard")
check(legacy.billingCycleStart == GrokBotUsageParser.timestamp(legacyFixture["currentPeriodStart"]), "explicit start is retained")
check(legacy.detail?.contains("共用额度") == false, "legacy sharing is not claimed without native confirmation")

var expiredFixture = fixture
expiredFixture["nextResetTimestampUtc"] = "2026-10-01T12:00:00Z"
let expired = GrokBotUsageParser.reading(payload: expiredFixture, sourceIdentity: identity, now: now)
check(expired.resetStatusText == "重置时间已到，待刷新确认", "elapsed boundary is not reported as recovered")
check(expired.percent == 36, "elapsed reset never fabricates replenishment")

for bad: Any in [true, "NaN", "Infinity", -1, NSNull()] {
    var payload = fixture
    payload["usagePercent"] = bad
    let reading = GrokBotUsageParser.reading(payload: payload, sourceIdentity: identity, now: now)
    if case .failed = reading.state {} else { failures.append("invalid percentage must fail: \(bad)") }
    check(reading.percent == nil && reading.updatedAt == nil, "invalid percentage cannot be zero or fresh")
    check(reading.sourceIdentity == identity && reading.lastAttemptAt == now, "failure keeps identity and attempt time")
}
var absent = fixture
absent.removeValue(forKey: "usagePercent")
check(GrokBotUsageParser.reading(payload: absent, sourceIdentity: identity, now: now).percent == nil, "missing native percentage does not become zero")
var noLimit = fixture
noLimit["hasNonZeroIncludedLimit"] = false
let noLimitReading = GrokBotUsageParser.reading(payload: noLimit, sourceIdentity: identity, now: now)
if case .unconfigured = noLimitReading.state {} else { failures.append("zero included limit must be unavailable") }
check(noLimitReading.percent == nil, "no included limit does not mean 100 percent available")
var pooled = fixture
pooled["usesPooledEnterpriseAllowance"] = true
check(GrokBotUsageParser.reading(payload: pooled, sourceIdentity: identity, now: now).percent == nil, "pooled enterprise unsupported rather than guessed")
var overage = fixture
overage["usagePercent"] = 120
check(GrokBotUsageParser.reading(payload: overage, sourceIdentity: identity, now: now).percent == 0, "valid overage clamps remaining to zero")
var wrongMeter = fixture
wrongMeter["planUsage"] = ["totalPercentUsed": 13]
check(GrokBotUsageParser.reading(payload: wrongMeter, sourceIdentity: identity, now: now).percent == 36, "legacy Cursor plan meter cannot override native Grok meter")

let seconds = 1_794_052_800.0
let date = Date(timeIntervalSince1970: seconds)
check(GrokBotUsageParser.timestamp(seconds) == date, "timestamp seconds")
check(GrokBotUsageParser.timestamp(seconds * 1000) == date, "timestamp milliseconds")
check(GrokBotUsageParser.timestamp(["seconds": String(Int(seconds)), "nanos": 500_000_000]) == date.addingTimeInterval(0.5), "protobuf object timestamp")
check(GrokBotUsageParser.timestamp("2026-11-05T12:00:00.500Z") != nil, "protobuf fractional ISO timestamp")
for invalid: Any in [true, 0, -1, "NaN", seconds * 1_000_000, "no-date", ["seconds": seconds, "nanos": -1]] {
    check(GrokBotUsageParser.timestamp(invalid) == nil, "invalid timestamp rejects wrong units and booleans")
}
var noDate = fixture
noDate["nextResetTimestampUtc"] = true
let noDateReading = GrokBotUsageParser.reading(payload: noDate, sourceIdentity: identity, now: now)
check(noDateReading.state == .ok && noDateReading.billingCycleEnd == nil, "invalid date leaves valid usage available, recovery unknown")

let otherAccount = GrokBotUsageParser.identity(accountKey: "fixture-account-b", teamID: nil)
let teamAccount = GrokBotUsageParser.identity(accountKey: "fixture-account-a", teamID: "42")
check(identity != otherAccount && identity != teamAccount, "account and team changes isolate ledgers")
check(!identity.contains("fixture-account") && identity.count == 72, "identity uses SHA256 without clear account key")
let failedOther = GrokBotUsageParser.failure("fixture", identity: otherAccount, now: now)
check(!failedOther.retainingLastSuccess(native).hasReading, "switching accounts cannot retain the previous balance")

func secretFixture(active: String = "a", team: Any? = nil, version: Any = 1) throws -> Data {
    // Fixture ciphertext only: never decrypt, access keychain, or read local secrets.
    var first: [String: Any] = ["cursor-access-token": Data("v10fixture-a".utf8).base64EncodedString(),
                                "cursor-refresh-token": "ignored", "cursor-account-profile": "ignored"]
    if let team { first["cursor-selected-team-id"] = team }
    let inner: [String: Any] = ["active": active, "accounts": [
        "a": first, "b": ["cursor-access-token": Data("v10fixture-b".utf8).base64EncodedString()],
    ]]
    let serialized = String(data: try JSONSerialization.data(withJSONObject: inner), encoding: .utf8)!
    return try JSONSerialization.data(withJSONObject: ["version": version, "cursor-accounts": serialized])
}
do {
    let a = try GrokBotCredentialVault.storedAccount(from: secretFixture())
    let b = try GrokBotCredentialVault.storedAccount(from: secretFixture(active: "b"))
    let team = try GrokBotCredentialVault.storedAccount(from: secretFixture(team: "42"))
    check(a.encryptedToken != b.encryptedToken && a.sourceIdentity != b.sourceIdentity, "active account selects its own token and identity")
    check(team.teamID == "42" && a.sourceIdentity != team.sourceIdentity, "selected team is canonical and scoped")
    let stableResponse = GrokBotCredentialVault.responseScopeFailure(expectedIdentity: a.sourceIdentity,
        currentSecrets: try secretFixture(), now: now)
    check(stableResponse == nil, "unchanged active account can publish response")
    let switchedResponse = GrokBotCredentialVault.responseScopeFailure(expectedIdentity: a.sourceIdentity,
        currentSecrets: try secretFixture(active: "b"), now: now)
    check(switchedResponse?.sourceIdentity == b.sourceIdentity && switchedResponse?.hasReading == false,
          "late response identifies new account and refuses departed account success")
    check(switchedResponse?.retainingLastSuccess(native).hasReading == false,
          "late account switch cannot revive departed account reading")
    let switchedTeam = GrokBotCredentialVault.responseScopeFailure(expectedIdentity: a.sourceIdentity,
        currentSecrets: try secretFixture(team: "42"), now: now)
    check(switchedTeam?.sourceIdentity == team.sourceIdentity && switchedTeam?.hasReading == false,
          "late team switch refuses old scope success")
    let unknownResponse = GrokBotCredentialVault.responseScopeFailure(expectedIdentity: a.sourceIdentity,
        currentSecrets: nil, now: now)
    check(unknownResponse?.retainingLastSuccess(native).hasReading == false,
          "unconfirmed response scope cannot revive old account")
    for bad: Any in [true, "encrypted-team", Data("v10fixture-team".utf8).base64EncodedString(), -1, 1.5] {
        do { _ = try GrokBotCredentialVault.storedAccount(from: secretFixture(team: bad)); failures.append("invalid team must fail without personal fallback") }
        catch {}
    }
    do { _ = try GrokBotCredentialVault.storedAccount(from: secretFixture(active: "missing")); failures.append("missing active account cannot fall back") } catch {}
    do { _ = try GrokBotCredentialVault.storedAccount(from: secretFixture(version: true)); failures.append("boolean is not supported schema version") } catch {}
} catch { failures.append("fixture secrets should decode: \(error)") }

if failures.isEmpty { print("Grok Bot 离线解析与账户隔离检查通过") }
else { failures.forEach { print("FAIL: \($0)") }; exit(1) }
