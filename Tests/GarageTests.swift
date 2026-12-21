// SPDX-License-Identifier: MPL-2.0

import Foundation

func garageTests(_ root: URL) throws {
    try cleanupTests(root)
    func zip(_ name: String) -> URL { root.appendingPathComponent(name + ".zip") }
    let a = zip("01-start"), b = zip("05-other-vehicle"), c = zip("09-third-vehicle")
    let mixed = zip("10-three-vehicles"), split = zip("11-subfolders")
    let fm = FileManager.default
    var check = Garage()
    let firstZIP = zip("deletion-test"), secondZIP = zip("replacement-test")
    try fm.copyItem(at: a, to: firstZIP)
    try fm.copyItem(at: b, to: secondZIP)
    let imported = try check.merge([firstZIP, secondZIP])
    precondition(imported.files.map(\.url) == [firstZIP, secondZIP])
    precondition(fm.fileExists(atPath: firstZIP.path) && fm.fileExists(atPath: secondZIP.path))
    try Data(contentsOf: c).write(to: secondZIP, options: .atomic)
    do { try imported.files[1].deleteOriginal(); fatalError("Deleted a replacement ZIP") }
    catch ImportError.invalid {}
    try imported.files[0].deleteOriginal()
    precondition(!fm.fileExists(atPath: firstZIP.path) && fm.fileExists(atPath: secondZIP.path))
    precondition(check.known.count == 2 && check.current.report != nil)
    print("OK · ZIP deletion is opt-in and preserves changed files and imported history")

    let storage = GarageStorage(directory: root.appendingPathComponent("garage"))
    var old = Library()
    _ = try old.merge([a])
    precondition(old.vinSuffix == "RE-A")
    old.vinSuffix = nil // Backups from before the masked VIN was introduced.
    old.contract = .original
    old.contract!.allowance = 91_000
    old.rates.electricity = 0.21
    old.favorites = Data("[1]".utf8)
    try storage.old.commit(old)
    let linkA = DriveLink(name: "A", bookmark: Data("first".utf8))
    try storage.old.saveLink(linkA)
    var garage = try storage.read()
    precondition(garage.known.count == 1 && garage.current.link?.device == linkA.device)
    precondition(garage.current.maskedVIN == nil)
    let before = garage.current.library.history.count
    _ = try garage.merge([a])
    precondition(garage.current.maskedVIN == "*****RE-A")
    precondition(garage.current.garageLabel == "XPENG · *****RE-A")
    precondition(garage.current.library.history.count == before && garage.current.library.history.imports.count == 1)
    let restoredVIN = try Library.decode(garage.current.library.backup())
    precondition(restoredVIN.vinSuffix == "RE-A")
    var invalid = restoredVIN
    invalid.vinSuffix = "INVALID"
    do {
        _ = try Library.decode(invalid.backup())
        fatalError("Accepted an invalid VIN suffix")
    } catch HistoryError.damaged {}
    precondition(Telemetry.validSuffix("259E"))
    let idA = garage.current.id
    garage.current.rename("  Alba ", model: "G6")
    _ = try garage.merge([b, c, zip("02-continuation"), a])
    precondition(garage.known.count == 3 && garage.current.id == idA)
    precondition(Set(garage.known.compactMap(\.key)).count == 3)
    precondition(garage.known.map { $0.library.history.count } == [901, 901, 901])
    precondition(garage.known.map { $0.report!.distance } == [4, 4, 6])
    precondition(garage.known.map { $0.report!.odometer } == [104, 104, 32006])
    precondition(garage.vehicles[1].library.contract == nil)
    precondition(garage.vehicles[1].library.favorites.isEmpty && garage.vehicles[2].link == nil)
    let idB = garage.vehicles[1].id, idC = garage.vehicles[2].id
    garage.select(idB)
    var removing = garage
    removing.remove(idA)
    precondition(removing.current.id == idB && removing.current.maskedVIN == "*****RE-B")
    precondition(removing.known.count == 2)
    garage.current.rename("Bleue", model: "G9")
    garage.current.library.rates.electricity = 0.41
    let linkB = DriveLink(name: "B", bookmark: Data("second".utf8))
    garage.current.link = linkB
    try storage.commit(garage)
    garage = try storage.read()
    precondition(garage.current.id == idB && garage.current.title == "Bleue")
    precondition(garage.current.library.rates.electricity == 0.41)
    precondition(garage.vehicles[0].library.contract?.allowance == 91000 && garage.vehicles[0].title == "Alba")
    precondition(garage.vehicles[0].library.favorites == old.favorites)
    precondition(garage.vehicles[0].link?.device == linkA.device && garage.current.link?.device == linkB.device)
    precondition(!fm.fileExists(atPath: storage.old.file.path))
    let data = try Data(contentsOf: storage.manifest)
    precondition(data.range(of: Data("TEST-TRAJECTOIRE".utf8)) == nil)
    try deviceUpdateTests(garage, root: root)
    let originalIDs = garage.vehicles.map(\.revision)
    do {
        _ = try garage.merge([zip("06-next-year"), zip("08-invalid")])
        fatalError("Partially applied a multi-vehicle batch")
    } catch ImportError.invalid {}
    precondition(garage.vehicles.map(\.revision) == originalIDs)
    print("OK · Migration, three vehicles, persistent selection, isolated settings and atomic imports")

    for source in [mixed, split] {
        var parts = Garage()
        _ = try parts.merge([source, source, c, b, a])
        precondition(parts.known.count == 3)
        precondition(parts.vehicles.allSatisfy { $0.library.history.count == 901 && $0.library.history.imports.count == 1 })
        precondition(parts.vehicles.map { $0.report!.odometer } == [104, 104, 32006])
        precondition(parts.vehicles.allSatisfy { $0.report?.trips.count == 1 && $0.report?.charges.count == 1 })
        let third = try Telemetry.load(c)
        precondition(parts.vehicles[2].report?.dailyCSV == third.dailyCSV)
        precondition(parts.vehicles[0].report?.dailyCSV != third.dailyCSV)
        parts.reset(all: true)
        _ = try parts.merge([source])
        precondition(parts.known.count == 3 && parts.vehicles.allSatisfy { $0.library.history.count == 901 })
    }
    print("OK · Interleaved rows, subfolders, per-vehicle deduplication and reimport after removal")

    func folder(_ name: String) throws -> DriveFolder {
        let url = root.appendingPathComponent(name)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        return DriveFolder(url: url)
    }
    let folderA = try folder("car-a"), folderB = try folder("car-b")
    let carA = garage.vehicles[0], carB = garage.vehicles[1]
    let first = try folderA.exchange(carA.library, fresh: false, link: linkA, expected: carA.key)
    let second = try folderB.exchange(carB.library, fresh: false, link: linkB, expected: carB.key)
    try garage.accept(first, for: idA)
    try garage.accept(second, for: idB)
    let other = DriveLink(name: "A", bookmark: Data())
    let restored = try folderA.exchange(Library(), fresh: true, link: other)
    precondition(restored.library.name == "Alba" && restored.library.model == "G6")
    var more = restored.library
    _ = try more.merge([zip("06-next-year")])
    _ = try folderA.exchange(more, fresh: false, link: restored.link)
    let late = try folderA.exchange(carA.library, fresh: false, link: first.link, expected: carA.key)
    garage.select(idC)
    try garage.accept(late, for: idA)
    precondition(garage.current.id == idC && garage.vehicles.map { $0.library.history.count } == [1802, 901, 901])
    do {
        try garage.connect(linkA, folder: folderA.url)
        fatalError("Reused the same folder")
    } catch DriveError.inUse {}
    garage.select(idB)
    garage.reset(all: false)
    precondition(garage.current.key == carB.key && garage.current.link == nil)
    precondition(garage.current.library.rates.electricity == 0.41 && garage.current.report == nil)
    do {
        _ = try folderA.exchange(garage.current.library, fresh: false, link: linkB, expected: carB.key)
        fatalError("Populated empty history with a different vehicle")
    } catch HistoryError.vehicle {}
    _ = try garage.merge([b])
    precondition(garage.current.id == idB && garage.current.library.rates.electricity == 0.41)
    garage.select(idC)
    try garage.restore(try Library.decode(carB.library.backup()))
    precondition(garage.current.id == idB && garage.vehicles[0].link?.device == linkA.device)
    garage.reset(all: true)
    try storage.commit(garage)
    let final = try storage.read()
    precondition(final.vehicles.map(\.id) == [idA, idC] && final.vehicles.first?.library.history.count == 1802)
    precondition(fm.fileExists(atPath: folderB.url.appendingPathComponent(second.link.copies[0].name).path))
    let broken = storage.directory.appendingPathComponent("Vehicle-" + final.vehicles[0].revision.uuidString + ".plist")
    let badData = Data("invalid".utf8)
    try badData.write(to: broken)
    var partial = try storage.read()
    precondition(partial.vehicles[0].unavailable && partial.vehicles[1].report?.distance == 6)
    partial.select(idC)
    partial.current.rename("Nova", model: "P7")
    try storage.commit(partial)
    let unchanged = try Data(contentsOf: broken)
    precondition(unchanged == badData)
    do {
        _ = try partial.merge([a])
        fatalError("Overwrote unreadable history")
    } catch HistoryError.damaged {}
    try partial.restore(carA.library)
    try storage.commit(partial)
    let recovered = try storage.read()
    precondition(!recovered.current.unavailable && recovered.current.id == idA && recovered.vehicles[1].title == "Nova")
    print("OK · Isolated corruption and recovery without losing other vehicles")
    print("OK · Separate folders, delayed sync, targeted restore, clearing and removal")
}

// Simulate a denied unlink after a successful index switch, then a fresh launch.
private func cleanupTests(_ root: URL) throws {
    let fm = FileManager.default
    let directory = root.appending(path: "cleanup")
    let storage = GarageStorage(directory: directory)
    var garage = Garage()
    _ = try garage.merge([root.appending(path: "10-three-vehicles.zip")])
    try storage.commit(garage)
    func file(_ id: UUID) -> URL { directory.appending(path: "Vehicle-" + id.uuidString + ".plist") }
    let removed = file(garage.current.revision)
    let key = garage.current.key
    let orphan = file(UUID())
    try fm.copyItem(at: removed, to: orphan)
    let legacy = directory.appending(path: "report.json")
    try Data().write(to: legacy)
    var blocked = storage
    blocked.removeFile = { url in
        if url.lastPathComponent == removed.lastPathComponent { throw CocoaError(.fileWriteNoPermission) }
        try LocalFiles.remove(url)
    }
    garage.reset(all: true)
    let status = try blocked.commit(garage)
    let reopened = try storage.read()
    precondition(status == .pending && fm.fileExists(atPath: removed.path))
    precondition(!reopened.vehicles.contains { $0.key == key } && reopened.known.count == 2)
    precondition(!fm.fileExists(atPath: orphan.path) && !fm.fileExists(atPath: legacy.path))
    let active = file(reopened.current.revision)
    let untouched = directory.appending(path: "Vehicle-manual.plist")
    try fm.copyItem(at: active, to: untouched)
    let retry = try storage.retryCleanup()
    precondition(retry == .complete && !fm.fileExists(atPath: removed.path))
    precondition(fm.fileExists(atPath: active.path) && fm.fileExists(atPath: untouched.path))

    // Neither a directory nor a symlink may be removed as an obsolete revision.
    let folder = file(UUID()), link = file(UUID())
    try fm.createDirectory(at: folder, withIntermediateDirectories: false)
    try fm.createSymbolicLink(at: link, withDestinationURL: active)
    let unsafe = try storage.retryCleanup()
    precondition(unsafe == .pending && fm.fileExists(atPath: folder.path) && fm.fileExists(atPath: link.path))
    precondition(fm.fileExists(atPath: active.path))

    // No valid index means there is no authority to delete any revision.
    try fm.copyItem(at: active, to: orphan)
    try Data("damaged".utf8).write(to: storage.manifest)
    do {
        _ = try storage.retryCleanup()
        fatalError("Accepted corrupt index")
    } catch is DecodingError {}
    precondition(fm.fileExists(atPath: orphan.path))
    try fm.removeItem(at: storage.manifest)
    _ = try storage.retryCleanup()
    precondition(fm.fileExists(atPath: orphan.path) && fm.fileExists(atPath: active.path))
    let temporary = directory.appending(path: "Trajectoire-Portal-" + UUID().uuidString + ".zip")
    let manual = directory.appending(path: UUID().uuidString + ".zip")
    try Data().write(to: temporary)
    try Data().write(to: manual)
    let cleared = LocalFiles.clearDownloads(in: directory)
    precondition(cleared == .complete && !fm.fileExists(atPath: temporary.path))
    precondition(fm.fileExists(atPath: manual.path) && fm.fileExists(atPath: active.path))
    try LocalFiles.remove(temporary)
    print("OK · Temporary portal ZIP cleanup preserves unrelated files")
    print("OK · Failed deletion, restart, orphan recovery, protected files and invalid index")
}

private func deviceUpdateTests(_ original: Garage, root: URL) throws {
    var garage = original
    let vehicle = garage.current
    let inputs = SummaryInputs(vehicle, units: .kilometres)
    let snapshot = vehicle.summary(units: .kilometres)!
    let watch = snapshot.watchSummary
    precondition(watch.dailyKM == nil && watch.consumption == nil && snapshot.dailyKM?.count == 7)
    let watchData = try JSONEncoder().encode(watch)
    precondition(Snapshot.matches(watch, data: watchData))
    precondition(!Snapshot.matches(nil, data: watchData) && Snapshot.matches(nil, data: Data()))
    var chartChange = snapshot
    chartChange.dailyKM = nil
    precondition(chartChange != snapshot && chartChange.watchSummary == watch)

    let url = root.appendingPathComponent("widget.json")
    func checkWidget(_ state: WidgetSharing, changed: Bool) throws {
        let updated = try state.writeIfChanged(to: url)
        precondition(updated == changed)
    }
    try checkWidget(.enabled(snapshot), changed: true)
    try checkWidget(.enabled(snapshot), changed: false)
    var schedule = ReminderSchedule()
    let initial = schedule.changes(for: garage, enabled: true, interval: 7)!
    precondition(initial.filter { $0.identifier.hasSuffix(".export") }.count == 3)

    let daily = Reminder.plan(garage, interval: 1).filter { $0.repeatsDaily }
    precondition(daily.count == 3 && daily.allSatisfy { $0.identifier.hasSuffix(".export") })
    precondition(initial.allSatisfy { !$0.repeatsDaily })
    let calendar = Calendar.current
    let first = daily[0].date!
    let time = daily[0].triggerComponents(now: first.addingTimeInterval(120), calendar: calendar)
    precondition(time.day == nil && time.month == nil && time.year == nil)
    let second = calendar.nextDate(after: first, matching: time, matchingPolicy: .nextTime)!
    precondition(abs(second.timeIntervalSince(calendar.date(byAdding: .day, value: 1, to: first)!)) < 1)
    precondition(initial[0].triggerComponents(now: first, calendar: calendar).year != nil)
    var link = vehicle.link!
    link.checked = Date()
    try garage.accept(DriveResult(link: link, library: vehicle.library, changed: false, report: nil), for: vehicle.id)
    garage.current.syncError = "offline"
    precondition(inputs == SummaryInputs(garage.current, units: .kilometres))
    precondition(schedule.changes(for: garage, enabled: true, interval: 7) == nil)
    garage.current.rename("New name", model: "G9")
    precondition(garage.current.summary(units: .kilometres) == snapshot)
    precondition(schedule.changes(for: garage, enabled: true, interval: 7) == nil)

    let miles = garage.current.summary(units: .miles)!
    precondition(!Snapshot.matches(miles.watchSummary, data: watchData))
    try checkWidget(.enabled(miles), changed: true)
    garage.select(garage.vehicles[2].id)
    precondition(garage.current.summary(units: .miles)?.watchSummary != miles.watchSummary)
    precondition(schedule.changes(for: garage, enabled: true, interval: 7) == nil)
    let active = SummaryInputs(garage.current, units: .miles)
    garage.vehicles[0].library.book.expenses.append(Expense(dueKM: 1))
    precondition(active == SummaryInputs(garage.current, units: .miles))
    let pending = schedule.changes(for: garage, enabled: true, interval: 7)!
    precondition(pending.contains { $0.identifier.hasSuffix(".km") && $0.date == nil })
    garage.vehicles[0].library.book.expenses[0].note = "New note"
    precondition(schedule.changes(for: garage, enabled: true, interval: 7) == nil)
    precondition(schedule.changes(for: garage, enabled: true, interval: 8) != nil)
    garage.reset(all: false)
    precondition(garage.current.summary(units: .miles) == nil)
    precondition(schedule.changes(for: garage, enabled: true, interval: 8) != nil)
    precondition(schedule.changes(for: garage, enabled: false, interval: 8) == [])
    precondition(schedule.changes(for: garage, enabled: false, interval: 9) == nil)
    precondition(schedule.changes(for: garage, enabled: true, interval: 9) != nil)
    try checkWidget(.enabled(nil), changed: true)
    try checkWidget(.enabled(nil), changed: false)
    try checkWidget(.disabled, changed: true)
    try checkWidget(.disabled, changed: false)
    precondition(!FileManager.default.fileExists(atPath: url.path))
    print("OK · Widget writes, Watch payloads and garage reminders after sync, selection, edits and reset")
}
