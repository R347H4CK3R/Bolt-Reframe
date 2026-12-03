"""Source wiring gate; add --swift to execute the exact schedule date helper."""
from pathlib import Path
import re
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[2]
screen = (root / "Sources/BoltDailyReviewScreen.swift").read_text()
app = (root / "Sources/OneKitApp.swift").read_text()
scheduler = (root / "Sources/BoltMemoryScreen.swift").read_text()
review = (root / "Sources/BoltDailyReview.swift").read_text()
assert re.search(r'@AppStorage\(BoltDailyReview.enabledKey\) private var automatic', screen)
assert re.search(r'Toggle\("Check automatically once a day", isOn: automaticSchedule\)', screen)
assert re.search(r'set: \{ enabled in\s*guard enabled != automatic else \{ return \}\s*'
                 r'automatic = enabled\s*memory.schedule\(network.mode\)\s*\}', screen)
assert screen.count("memory.schedule(network.mode)") == 1
assert re.search(r'@EnvironmentObject private var memory: BoltMemoryState', screen)
assert re.search(r'@EnvironmentObject private var network: BoltNetwork', screen)
assert app.count("BoltDailyReviewScreen()") == 2
assert "BoltDailyReview.enabledKey" not in app, "avoid adding a second observer at the app root"
assert ".environmentObject(network)" in app and ".environmentObject(memory)" in app
schedule = scheduler.split("func schedule(", 1)[1].split("struct BoltMemoryScreen", 1)[0]
assert schedule.count("submit(later)") == 1
ordered = ("cancel(taskRequestWithIdentifier:Self.refreshID)", "mode == .auto", "!$0.watches.isEmpty",
           "!$0.articles.isEmpty", "backgroundRequestDate(hasOnlineWork: hasOnlineWork)",
           "BGAppRefreshTaskRequest(identifier:Self.refreshID)", "submit(later)")
positions = [schedule.index(part) for part in ordered]
assert positions == sorted(positions)
print("PASS: Daily Review persists first, then calls the current scheduler once; shared ID and online work preserved", flush=True)

if "--swift" in sys.argv:
    start = review.index("    static func backgroundRequestDate(")
    end = review.index("    private static func localChecks()", start)
    declaration = re.search(r"    static let enabledKey = [^\n]+", review).group()
    fixture = """
let name = "bolt.daily.review.tests." + UUID().uuidString
let defaults = UserDefaults(suiteName: name)!
defer { defaults.removePersistentDomain(forName: name) }
var cal = Calendar(identifier: .gregorian)
cal.timeZone = TimeZone(secondsFromGMT: 0)!
let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 9))!
let morning = cal.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 7))!
func date(_ hasOnlineWork: Bool) -> Date? {
    BoltDailyReview.backgroundRequestDate(now: now, calendar: cal, defaults: defaults, hasOnlineWork: hasOnlineWork)
}
precondition(date(false) == morning)
precondition(date(true) == now.addingTimeInterval(10800))
defaults.set(false, forKey: BoltDailyReview.enabledKey)
precondition(date(false) == nil)
precondition(date(true) == now.addingTimeInterval(10800))
defaults.set(true, forKey: BoltDailyReview.enabledKey)
precondition(date(false) == morning)
precondition(date(true) == now.addingTimeInterval(10800))
let evening = cal.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 23))!
precondition(BoltDailyReview.backgroundRequestDate(now: evening,
                                                  calendar: cal, defaults: defaults, hasOnlineWork: true) == evening.addingTimeInterval(10800))
let dstCalBase = Calendar(identifier: .gregorian)
var dstCal = dstCalBase
dstCal.timeZone = TimeZone(identifier: "America/Chicago")!
let springEve = dstCal.date(from: DateComponents(year: 2027, month: 3, day: 13, hour: 15))!
let springMorning = dstCal.date(from: DateComponents(year: 2027, month: 3, day: 14, hour: 7))!
precondition(BoltDailyReview.backgroundRequestDate(now: springEve, calendar: dstCal,
                                                  defaults: defaults, hasOnlineWork: false) == springMorning)
print("PASS: exact Foundation dates, opt-out isolation and re-opt-in")
"""
    with tempfile.TemporaryDirectory(prefix="bolt-daily-test-") as tmp:
        test = Path(tmp) / "main.swift"
        test.write_text("import Foundation\n" + "enum BoltDailyReview {\n" + declaration + "\n" +
                        review[start:end] + "}\n" + fixture)
        subprocess.run(["swift", str(test)], check=True)
