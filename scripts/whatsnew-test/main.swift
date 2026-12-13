import Foundation

// The real Sources/WhatsNewCatalog.swift is compiled alongside this file: the rule that opens
// What's new once after an update, and never on a fresh install.

var failures = 0
func check(_ name: String, _ condition: Bool, _ detail: String = "") {
    if condition { print("  ok   \(name)") }
    else { print("  FAIL \(name) \(detail)"); failures += 1 }
}

func entry(_ id: String, available: Bool = true) -> WhatsNewEntry {
    WhatsNewEntry(id: id, heading: "", description: "", demo: .tapIcon, icon: "", available: { available })
}

let catalog = [
    WhatsNewRelease(version: "9.22.0", entries: [entry("future")]),
    WhatsNewRelease(version: "9.21.0", entries: [entry("c1"), entry("c2")]),
    WhatsNewRelease(version: "9.20.1", entries: []),
    WhatsNewRelease(version: "9.20.0", entries: [entry("b1")]),
    WhatsNewRelease(version: "9.19.0", entries: [entry("a1"), entry("a2")]),
]

func decide(_ stored: String?, _ current: String, fresh: Bool = false, onboarded: Bool = true,
            _ releases: [WhatsNewRelease] = catalog) -> WhatsNewGate.Decision {
    WhatsNewGate.decide(stored: stored, current: current, freshInstall: fresh,
                        onboardingDone: onboarded, releases: releases)
}

var d = decide(nil, "9.21.0", fresh: true)
check("a fresh install shows nothing and remembers the version", d.show.isEmpty && d.store == "9.21.0")

d = decide("9.19.0", "9.21.0", onboarded: false)
check("before onboarding nothing shows, even after an update", d.show.isEmpty && d.store == "9.21.0")

d = decide(nil, "9.21.0")
check("an update from a build without the page shows only this version", d.show.map(\.version) == ["9.21.0"] && d.store == "9.21.0")

d = decide("9.19.0", "9.21.0")
check("an update shows every version since the stored one, newest first", d.show.map(\.version) == ["9.21.0", "9.20.0"])

d = decide("9.20.0", "9.21.0")
check("versions newer than the app are never shown", d.show.map(\.version) == ["9.21.0"])

d = decide("9.21.0", "9.21.0")
check("the same version shows and stores nothing", d.show.isEmpty && d.store == nil)

d = decide("9.21.0", "9.20.0")
check("a downgrade shows nothing and keeps the newer stored version", d.show.isEmpty && d.store == nil)

d = decide("9.20.0", "9.20.1")
check("a release with no cards shows nothing but moves the stored version on", d.show.isEmpty && d.store == "9.20.1")

d = decide(nil, "9.20.5")
check("a version missing from the catalog shows nothing but is remembered", d.show.isEmpty && d.store == "9.20.5")

d = decide("9.20.0", "9.21.0", [WhatsNewRelease(version: "9.21.0", entries: [entry("cast", available: false), entry("ok")])])
check("cards this build does not have are left out", d.show.first?.entries.map(\.id) == ["ok"])

d = decide("9.20.0", "9.21.0", [WhatsNewRelease(version: "9.21.0", entries: [entry("cast", available: false)])])
check("a release with only missing features does not open the page", d.show.isEmpty && d.store == "9.21.0")

d = decide("9.20.0", "9.21.0-beta.1")
check("a test build of the next version does not show that version's news", d.show.isEmpty && d.store == "9.21.0-beta.1")

let many = [
    WhatsNewRelease(version: "2.0.0", entries: (1...4).map { entry("n\($0)") }),
    WhatsNewRelease(version: "1.0.0", entries: [entry("n1")] + (5...9).map { entry("n\($0)") }),
]
let ids = WhatsNewCatalog.newEntries(many).map(\.id)
check("new cards keep their order, drop repeats and stop at the limit",
      ids == Array(["n1", "n2", "n3", "n4", "n5", "n6", "n7", "n8", "n9"].prefix(WhatsNewCatalog.maxNew)), "\(ids)")

check("Settings shows the newest release not newer than the app",
      WhatsNewCatalog.latestUpTo("9.21.3", releases: catalog).map(\.version) == ["9.21.0"]
      && WhatsNewCatalog.latestUpTo("9.20.1", releases: catalog).map(\.version) == ["9.20.0"]
      && WhatsNewCatalog.latestUpTo("9.18.0", releases: catalog).isEmpty)

let versions = WhatsNewCatalog.releases.map(\.version)
check("the catalog is newest first", versions == versions.sorted { WhatsNewCatalog.compareVersions($0, $1) > 0 })
let allIds = (WhatsNewCatalog.releases.flatMap(\.entries) + WhatsNewCatalog.coreFeatures).map(\.id)
let coreIds = WhatsNewCatalog.coreFeatures.map(\.id)
check("core ids are unique", Set(coreIds).count == coreIds.count)
check("every card has words", !(WhatsNewCatalog.releases.flatMap(\.entries) + WhatsNewCatalog.coreFeatures)
    .contains { $0.heading.isEmpty || $0.description.isEmpty }, "\(allIds)")

print(failures == 0 ? "What's new: all passed" : "What's new: \(failures) failed")
exit(failures == 0 ? 0 : 1)
