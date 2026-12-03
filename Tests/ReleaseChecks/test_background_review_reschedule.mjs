// Pass the fully overlaid Sources/OneKitApp.swift path to this source gate.
import { readFileSync } from "node:fs";
import { strict as assert } from "node:assert";

export function validate(source) {
    const block = source.match(/\.backgroundTask\(\.appRefresh\(BoltMemoryState\.refreshID\)\) \{([\s\S]+?)\n        \}/)?.[1];
    assert.ok(block, "SwiftUI background refresh handler is missing");
    const awaits = [...block.matchAll(/\bawait\b[^\n]*/g)].map(match => match[0].trim());
    assert.equal(awaits[0], "await memory.schedule(network.mode)", "resubmit before cancellable network or notification work");
    assert.equal(awaits.filter(line => line === "await memory.schedule(network.mode)").length, 1, "resubmit once per launch");
    assert.ok(awaits.includes("await memory.refresh(through:network,limit:2)"), "preserve existing bounded public checks");
    assert.ok(awaits.includes("await BoltDailyReviewNotification.announce(report)"), "preserve the existing notification guard");
    assert.match(block, /if let report = BoltDailyReview\.refreshIfDue\(\)/);
}
validate(readFileSync(process.argv[2], "utf8"));
console.log("PASS resubmit next iOS background refresh before existing work");
