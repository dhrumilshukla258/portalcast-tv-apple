import XCTest

/// screens of this checkout. The last run's pictures of these tests go first.
private let pictureFolder = Result {
    let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("screens")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for picture in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
    where picture.lastPathComponent.hasPrefix("ui-") {
        try FileManager.default.removeItem(at: picture)
    }
    return folder
}

/// Walks through Home with the remote. The app answers itself (App/Debug/CannedServer.swift), so
/// every title is known: rows Watching, Alpha, Beta, Person (Cast), Gamma, Drama, Crime.
@MainActor
final class FocusTests: XCTestCase {
    /// Left running by a test that went back to where it began, for the next one: a start takes
    /// longer than most of the walks. A test that fails or ends elsewhere leaves nothing.
    private static var running: XCUIApplication?

    private func launch() -> XCUIApplication {
        continueAfterFailure = false
        _ = pictureFolder
        if let app = Self.running {
            Self.running = nil
            if app.state == .runningForeground { return app }
        }
        let app = XCUIApplication()
        app.launchArguments = ["-canned-answers"]
        app.launch()
        expectFocus("Home", in: app)
        return app
    }

    /// From a card of the Alpha row: its first card, then up to the tabs. Every row is at its first
    /// card then, as after a start.
    private func leaveFromAlpha(_ card: Int, _ app: XCUIApplication) {
        press(.left, times: card - 1)
        expectFocus("Alpha 1", in: app)
        press(.up, times: 3)
        leaveRunning(app)
    }

    private func leaveRunning(_ app: XCUIApplication) {
        expectFocus("Home", in: app)
        Self.running = app
    }

    private func press(_ button: XCUIRemote.Button, times: Int = 1) {
        for _ in 0..<times {
            XCUIRemote.shared.press(button)
            // With the press itself a quarter of a second, as fast as a thumb: the animations of the last step need not
            // be over.
            pause(0.05)
        }
    }

    private func pause(_ seconds: TimeInterval) { Thread.sleep(forTimeInterval: seconds) }

    /// Looks many times a second; XCTest's own waiting looks once a second, and first after one.
    private func becomes(_ isTrue: () -> Bool, within seconds: TimeInterval = 5) -> Bool {
        let end = Date(timeIntervalSinceNow: seconds)
        repeat {
            if isTrue() { return true }
            pause(0.05)
        } while Date() < end
        return false
    }

    private func labelled(_ label: String) -> NSPredicate { NSPredicate(format: "label == %@ OR label BEGINSWITH %@", label, label + ",") }

    /// A page is there once this is on it: after resting on its tab, or when it has loaded.
    private func waitFor(_ label: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let sign = app.descendants(matching: .any).matching(labelled(label)).firstMatch
        XCTAssertTrue(becomes { sign.exists }, "\"\(label)\" never came", file: file, line: line)
    }

    /// Focus on a page or panel that has just opened or closed: a key during that would be lost, as for a person.
    private func expectPage(_ label: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        expectFocus(label, in: app, file: file, line: line)
        pause(0.45)
    }

    /// From a page of another tab, which leaves Home as it was: Back to its tab, Back to Home.
    private func leave(_ tab: String, _ app: XCUIApplication) {
        press(.menu)
        expectFocus(tab, in: app)
        press(.menu)
        waitFor("Watching 1", in: app)
        leaveRunning(app)
    }

    private func focused(in app: XCUIApplication) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true"))
    }

    /// A card's label can go on after its title: "Watching 1, 50 min left".
    private func expectFocus(_ label: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let wanted = focused(in: app).matching(labelled(label)).firstMatch
        if becomes({ wanted.exists }) { return }
        let actual = focused(in: app).firstMatch
        // A crash looks like a lost focus otherwise.
        if app.state != .runningForeground { return XCTFail("The app is gone (state \(app.state.rawValue)), before \"\(label)\"", file: file, line: line) }
        var message = "Focus is on \(actual.exists ? "\"\(actual.label)\"" : "nothing"), not on \"\(label)\""
        // One failure ends the test, so a picture that cannot be written is told in the same one.
        if let problem = screenProblem("focus-not-on-\(label)") { message += "; \(problem)" }
        XCTFail(message, file: file, line: line)
    }

    private func keepScreen(_ name: String) {
        // What lost the focus just now still has its outline for a moment.
        pause(0.3)
        if let problem = screenProblem(name) { XCTFail(problem) }
    }

    /// Keeps a picture of the screen in the result and as a file; says why when the file cannot be
    /// written.
    private func screenProblem(_ name: String) -> String? {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        do {
            let folder = try pictureFolder.get()
            try screenshot.pngRepresentation.write(to: folder.appendingPathComponent("ui-\(name).png"))
            let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
            print("Pictures in \(folder.path): \(files)")
            return nil
        } catch {
            return "the picture \(name) was not written: \(error)"
        }
    }

    /// Prints what a start costs, three times over, to compare from build to build: from the process's start to Home's
    /// rows, without the intro, and the memory once their pictures are in.
    func testWhatAStartCosts() throws {
        Self.running = nil
        var seen: [String] = []
        for _ in 0..<3 {
            let app = XCUIApplication()
            app.launchArguments = ["-canned-answers", "-measure-start"]
            app.launch()
            let filters = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Filters' AND value CONTAINS 'MB'")).firstMatch
            XCTAssertTrue(becomes({ filters.exists }, within: 15), "Home never came")
            seen.append(filters.value as? String ?? "?")
            app.terminate()
        }
        print("MEASURED start to Home, canned answers: \(seen.joined(separator: "; "))")
    }

    func testDownThroughTheRowsAndUpAgain() {
        let app = launch()
        let stops = ["Home", "Movies", "Watching 1", "Alpha 1", "Beta 1", "Person 1", "Gamma 1", "Drama 1", "Crime 1"]
        for stop in stops.dropFirst() {
            press(.down)
            expectFocus(stop, in: app)
        }
        keepScreen("home-last-row")
        press(.down)
        pause(0.3)
        expectFocus("Crime 1", in: app)
        for stop in stops.dropLast().reversed() {
            press(.up)
            expectFocus(stop, in: app)
        }
        leaveRunning(app)
    }

    func testARowKeepsItsPlace() {
        let app = launch()
        press(.down, times: 3)
        expectFocus("Alpha 1", in: app)
        press(.right, times: 4)
        expectFocus("Alpha 5", in: app)
        press(.left)
        expectFocus("Alpha 4", in: app)
        press(.down)
        expectFocus("Beta 1", in: app)
        press(.up)
        expectFocus("Alpha 4", in: app)
        press(.left, times: 5)
        leaveFromAlpha(1, app)
    }

    func testFocusComesBackFromATitle() {
        let app = launch()
        press(.down, times: 3)
        press(.right)
        expectFocus("Alpha 2", in: app)
        press(.select)
        expectPage("Play", in: app)
        XCTAssertTrue(app.staticTexts["Alpha 2"].exists)
        press(.right)
        expectFocus("+ My List", in: app)
        press(.menu)
        expectPage("Alpha 2", in: app)
        leaveFromAlpha(2, app)
    }

    /// The canned server has no film to give: the panel says so, and Back leads to the page.
    func testThePlayerOpensAndCloses() {
        let app = launch()
        press(.down, times: 3)
        press(.select)
        expectPage("Play", in: app)
        press(.select)
        expectPage("Retry", in: app)
        keepScreen("player-problem")
        press(.menu)
        expectPage("Play", in: app)
        press(.menu)
        leaveFromAlpha(1, app)
    }

    /// Opens at its first episode; seasons over the episodes, the show left of them.
    func testASeriesAndItsEpisodes() {
        let app = launch()
        press(.down, times: 6)
        expectFocus("Gamma 1", in: app)
        // A film from the same row first: what differs then is only the series' page.
        press(.right)
        press(.select)
        expectPage("Play", in: app)
        press(.menu)
        expectPage("Gamma 2", in: app)
        press(.left)
        press(.select)
        expectPage("Part 1", in: app)
        press(.down, times: 2)
        expectFocus("Part 3", in: app)
        keepScreen("series")
        press(.up, times: 2)
        expectFocus("Part 1", in: app)
        press(.up)
        expectFocus("Season 1", in: app)
        press(.right)
        expectFocus("Season 2", in: app)
        press(.select)
        pause(0.3)
        press(.down)
        expectFocus("Part 1", in: app)
        press(.left)
        expectFocus("+ My List", in: app)
        press(.right)
        expectFocus("Part 1", in: app)
        press(.menu)
        expectPage("Gamma 1", in: app)
        let settings = app.descendants(matching: .any).matching(labelled("Settings")).firstMatch
        let trace = settings.exists ? settings.value as? String ?? "" : ""
        print("FOCUS from Back on: \(trace)")
        XCTAssertFalse(app.descendants(matching: .any)["focus-was-gone"].exists, "focus had to be brought back: \(trace)")
        press(.up, times: 6)
        leaveRunning(app)
    }

    /// A recent search, its results, and back up to the field.
    func testSearchAndItsResults() {
        let app = launch()
        press(.right, times: 3)
        expectFocus("Search", in: app)
        waitFor("found", in: app)
        press(.down, times: 2)
        expectFocus("All", in: app)
        press(.down)
        expectFocus("found", in: app)
        press(.select)
        // The recent ones went, and with them what had focus.
        expectFocus("Found 1", in: app)
        press(.right, times: 6)
        expectFocus("Found 7", in: app)
        keepScreen("search")
        press(.up)
        expectFocus("All", in: app)
        press(.right)
        press(.select)
        pause(0.3)
        press(.down)
        expectFocus("Found 1", in: app)
        press(.down)
        expectFocus("Found 7", in: app)
        press(.up)
        expectFocus("Found 1", in: app)
        press(.up)
        expectFocus("Movies (10)", in: app)
        leave("Search", app)
    }

    /// Holding OK on a card opens its menu; Back returns to the card.
    func testTheTitleMenu() {
        let app = launch()
        press(.down, times: 3)
        press(.right)
        expectFocus("Alpha 2", in: app)
        XCUIRemote.shared.press(.select, forDuration: 1.2)
        expectFocus("Mark as watched", in: app)
        press(.up)
        expectFocus("Add to My List", in: app)
        keepScreen("title-menu")
        press(.menu)
        expectPage("Alpha 2", in: app)
        leaveFromAlpha(2, app)
    }

    /// Another theme, and back to the tabs in it.
    func testSettings() {
        let app = launch()
        press(.right, times: 5)
        expectFocus("Settings", in: app)
        press(.left)
        expectFocus("My List", in: app)
        press(.right)
        expectFocus("Settings", in: app)
        press(.select)
        expectPage("Classic", in: app)
        press(.menu)
        expectPage("Settings", in: app)
        press(.select)
        expectPage("Classic", in: app)
        press(.down)
        expectFocus("Minimal", in: app)
        press(.select)
        press(.down, times: 2)
        expectFocus("Direct live streams", in: app)
        keepScreen("settings-minimal")
        press(.menu)
        // The tabs are other ones now, and focus is where it is without a new theme.
        expectFocus("Settings", in: app)
        press(.left)
        expectFocus("My List", in: app)
        keepScreen("home-minimal")
    }

    /// Chips, games, the channels of one, and "Find channel".
    func testSports() {
        let app = launch()
        press(.right, times: 2)
        expectFocus("Sports", in: app)
        waitFor("Game 1", in: app)
        press(.down)
        expectFocus("All", in: app)
        press(.down)
        expectFocus("Game 1", in: app)
        keepScreen("sports")
        press(.select)
        expectPage("Channel 1", in: app)
        press(.menu)
        expectPage("Game 1", in: app)
        press(.down)
        expectFocus("Game 2", in: app)
        press(.up, times: 2)
        expectFocus("All", in: app)
        press(.down)
        press(.down)
        press(.select)
        waitFor("Channel 3", in: app)
        keepScreen("find-channel")
        leave("Search", app)
    }

    /// "See all" of the Cast row, a person, a title of theirs, and back through all of them.
    func testCastAndAPerson() {
        let app = launch()
        press(.down, times: 5)
        expectFocus("Person 1", in: app)
        press(.right, times: 6)
        expectFocus("See all", in: app)
        press(.select)
        expectPage("Person 1", in: app)
        keepScreen("cast")
        press(.up)
        expectFocus("All", in: app)
        press(.down)
        press(.select)
        expectPage("Credit 1", in: app)
        keepScreen("person")
        press(.right)
        press(.select)
        expectPage("Play", in: app)
        press(.menu)
        expectPage("Credit 2", in: app)
        press(.menu)
        expectPage("Person 1", in: app)
        press(.menu)
        expectPage("See all", in: app)
    }

    /// A genre is required, then left out; the panel stays until Back, and Back again brings the rows.
    func testFilters() {
        let app = launch()
        press(.down)
        expectFocus("Movies", in: app)
        press(.right, times: 2)
        expectFocus("Filters", in: app)
        press(.left)
        expectFocus("Series", in: app)
        press(.right)
        expectFocus("Filters", in: app)
        press(.select)
        expectPage("Genre", in: app)
        press(.select)
        expectFocus("Any", in: app)
        press(.down)
        expectFocus("Drama", in: app)
        press(.select)
        expectFocus("Drama", in: app)
        keepScreen("filter-genres")
        press(.select)
        expectFocus("Not Drama", in: app)
        press(.select)
        press(.select)
        expectFocus("Drama", in: app)
        press(.menu)
        expectPage("Genre", in: app)
        keepScreen("filters")
        press(.menu)
        expectPage("Filters · 1", in: app)
        press(.down)
        expectFocus("Drama 1", in: app)
        keepScreen("filtered")
        press(.up)
        expectFocus("Movies", in: app)
        press(.down)
        expectFocus("Drama 1", in: app)
        press(.menu)
        expectFocus("Watching 1", in: app)
        press(.up, times: 2)
        leaveRunning(app)
    }

    /// Filters › IPTV categories, and back to the rows.
    func testCategories() {
        let app = launch()
        press(.down)
        press(.right, times: 2)
        press(.select)
        expectPage("Genre", in: app)
        press(.down, times: 3)
        expectFocus("IPTV categories · Movies", in: app)
        press(.select)
        expectFocus("All", in: app)
        waitFor("Shelf 1", in: app)
        press(.right)
        expectFocus("Shelf 1", in: app)
        keepScreen("categories")
        press(.up)
        expectFocus("Sort: Latest", in: app)
        press(.down)
        expectFocus("Shelf 1", in: app)
        press(.left)
        expectFocus("All", in: app)
        press(.down)
        expectFocus("Category 1", in: app)
        press(.select)
        pause(0.3)
        press(.right)
        expectFocus("Shelf 1", in: app)
        press(.menu)
        expectPage("Filters", in: app)
        press(.down)
        expectFocus("Watching 1", in: app)
        press(.up, times: 2)
        leaveRunning(app)
    }

    func testMyList() {
        let app = launch()
        press(.right, times: 4)
        expectFocus("My List", in: app)
        waitFor("Saved 1", in: app)
        press(.down, times: 2)
        expectFocus("Saved 1", in: app)
        press(.right, times: 2)
        press(.down)
        expectFocus("Saved 9", in: app)
        press(.up, times: 2)
        expectFocus("My List", in: app)
        press(.right)
        expectFocus("Watched", in: app)
        leave("My List", app)
    }

    func testDownFromLiveTVReachesTheChannels() {
        let app = launch()
        press(.right)
        expectFocus("Live TV", in: app)
        waitFor("Channel 1", in: app)
        press(.down)
        expectFocus("Channel 1", in: app)
        press(.down)
        expectFocus("Channel 2", in: app)
        press(.left)
        expectFocus("All", in: app)
        press(.right)
        expectFocus("Channel 2", in: app)
        press(.up, times: 2)
        expectFocus("Live TV", in: app)
        press(.left)
        // Resting on the tab opens its page.
        waitFor("Watching 1", in: app)
        leaveRunning(app)
    }

    func testVersionsAreOffered() {
        let app = launch()
        press(.down, times: 3)
        press(.right, times: 2)
        expectFocus("Alpha 3", in: app)
        press(.select)
        waitFor("Available in 2 versions. Pick one:", in: app)
        pause(0.45)
        keepScreen("versions")
        press(.menu)
        expectPage("Alpha 3", in: app)
        leaveFromAlpha(3, app)
    }

    func testSeeAllAndBack() {
        let app = launch()
        press(.down, times: 3)
        press(.right, times: 6)
        expectFocus("Alpha 7", in: app)
        keepScreen("posters")
        press(.right, times: 4)
        expectFocus("See all", in: app)
        press(.select)
        expectFocus("Alpha 1", in: app)
        keepScreen("see-all")
        press(.menu)
        expectPage("See all", in: app)
        leaveFromAlpha(11, app)
    }

    func testAChipKeepsTheFocus() {
        let app = launch()
        press(.down)
        press(.select)
        expectFocus("Movies", in: app)
        press(.right)
        expectFocus("Series", in: app)
        press(.select)
        pause(0.3)
        expectFocus("Series", in: app)
        press(.up)
        leaveRunning(app)
    }

    /// From a row: tabs, then out with the second Back. From another tab: Home first.
    func testBack() {
        let app = launch()
        press(.right)
        expectFocus("Live TV", in: app)
        waitFor("Channel 1", in: app)
        press(.menu)
        expectFocus("Home", in: app)
        press(.down, times: 3)
        expectFocus("Alpha 1", in: app)
        press(.menu)
        expectFocus("Home", in: app)
        XCTAssertTrue(app.staticTexts["Press Back again to exit"].exists)
        press(.menu)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5) || app.state == .runningBackgroundSuspended)
    }
}
