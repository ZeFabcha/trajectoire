// SPDX-License-Identifier: MPL-2.0

import Foundation

func driveTests(_ root: URL) throws {
    let fm = FileManager.default
    let url = root.appendingPathComponent("Drive")
    try fm.createDirectory(at: url, withIntermediateDirectories: false)
    let folder = DriveFolder(url: url)
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    func file(_ name: String) -> URL { url.appendingPathComponent(name) }
    func names() throws -> Set<String> { Set(try fm.contentsOfDirectory(atPath: url.path)) }
    func link() -> DriveLink { DriveLink(name: "Drive", bookmark: Data("private-bookmark".utf8)) }
    func book(_ name: String) throws -> Library {
        var copy = Library()
        _ = try copy.merge([root.appendingPathComponent(name + ".zip")])
        return copy
    }
    var a = try book("01-start")
    let b = try book("02-continuation")
    a.rates.electricity = 0.19
    a.contract = .original
    a.contract!.allowance = 78000
    a.favorites = Data("[]".utf8)

    // A suffix-only upgrade should propagate even when both devices have every reading.
    let upgradeURL = root.appendingPathComponent("VIN-upgrade")
    try fm.createDirectory(at: upgradeURL, withIntermediateDirectories: false)
    let upgrade = DriveFolder(url: upgradeURL)
    var older = a
    older.vinSuffix = nil
    let original = try upgrade.exchange(older, fresh: false, link: link(), now: start)
    let peer = try upgrade.exchange(older, fresh: false, link: link(), now: start + 1)
    let updated = try upgrade.exchange(a, fresh: false, link: original.link, now: start + 2)
    precondition(updated.link.copies.count == 2)
    let received = try upgrade.exchange(older, fresh: false, link: peer.link, now: start + 3)
    precondition(received.changed && received.library.vinSuffix == "RE-A")
    precondition(received.library.history.imports.count == older.history.imports.count)
    print("OK · VIN suffix recovery across devices without duplicate readings")

    let empty = try folder.exchange(Library(), fresh: true, link: link(), now: start)
    let initial = try names()
    precondition(initial.isEmpty && empty.link.saved == nil)
    let first = try folder.exchange(a, fresh: false, link: empty.link, now: start)
    let snapshot = file(first.link.copies[0].name)
    let bytes = try Data(contentsOf: snapshot)
    precondition(bytes.range(of: first.link.bookmark) == nil)
    let backup = try Library.decode(bytes)
    precondition(backup.history.count == 451 && backup.contract?.allowance == 78000)
    let storage = LibraryStorage(directory: root.appendingPathComponent("local-link"))
    try storage.saveLink(first.link)
    let reopened = try storage.readLink()!
    let noop = try folder.exchange(a, fresh: false, link: reopened, now: start + 1)
    precondition(!noop.changed && noop.link.saved == start)
    let second = try folder.exchange(b, fresh: false, link: link(), now: start + 2)
    precondition(second.changed && second.library.history.count == 901)
    precondition(second.library.rates.electricity == b.rates.electricity)
    let together = try folder.exchange(a, fresh: false, link: first.link, now: start + 3)
    precondition(together.changed && together.library.history.count == 901)
    precondition(together.library.history.imports.last?.fromDrive == true)
    precondition(together.library.rates.electricity == 0.19)
    precondition(together.report?.dailyCSV == second.report?.dailyCSV)
    let again = try folder.exchange(second.library, fresh: false, link: second.link, now: start + 4)
    precondition(!again.changed && again.link.copies.count == 1)
    let fresh = try folder.exchange(Library(), fresh: true, link: link(), now: start + 5)
    precondition(fresh.library.history.count == 901 && fresh.library.rates.electricity == 0.19)
    precondition(fresh.library.contract?.allowance == 78000 && fresh.library.favorites == a.favorites)
    print("OK · Two devices, initial restore, overlapping data, journal, idempotence and private access")

    var state = together.link
    var latest = together.library
    try bytes.write(to: file("manual.plist"))
    let otherCopy = file(second.link.copies.first!.name)
    for step in 1...5 {
        latest.rates.petrol += 0.01
        state = try folder.exchange(latest, fresh: false, link: state, now: start + Double(10 + step)).link
    }
    let files = try names()
    precondition(state.copies.count == 3 && files.count == 6 && files.contains("manual.plist"))
    precondition(fm.fileExists(atPath: otherCopy.path) && !fm.fileExists(atPath: snapshot.path))
    let kept = file(state.copies.first!.name)
    try bytes.write(to: kept)
    latest.contract!.tolerance = 500
    state = try folder.exchange(latest, fresh: false, link: state, now: start + 16).link
    precondition(fm.fileExists(atPath: kept.path))
    let before = try names()
    do {
        _ = try folder.exchange(try book("05-other-vehicle"), fresh: false, link: link())
        fatalError("Accepted a different vehicle")
    } catch HistoryError.vehicle {}
    let damaged = file(state.copies.last!.name)
    try Data("invalid".utf8).write(to: damaged)
    do {
        _ = try folder.exchange(b, fresh: false, link: again.link)
        fatalError("Accepted a damaged file")
    } catch HistoryError.damaged {}
    let after = try names()
    precondition(before == after && b.history.count == 781)
    let missing = DriveFolder(url: root.appendingPathComponent("absent"))
    do {
        _ = try missing.exchange(latest, fresh: false, link: state)
        fatalError("Accepted a missing folder")
    } catch {}
    try fm.removeItem(at: damaged)
    let retry = try folder.exchange(latest, fresh: false, link: state, now: start + 17)
    let verified = try Library.read(file(retry.link.copies.last!.name))
    precondition(verified.contract?.tolerance == 500)
    try storage.saveLink(nil)
    let disconnected = try storage.readLink()
    let untouched = try names()
    precondition(disconnected == nil && untouched.contains("manual.plist") && !untouched.isEmpty)
    print("OK · Rotation, leases, rates, modified files, wrong vehicle, recovery and disconnect")
}
