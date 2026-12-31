// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

// Tests for what goes with the app as a whole: its words in other languages,
// the look for a newer version, the record kept for diagnostics, the window
// that asks for Accessibility access, and the settings behind them.

import CoreGraphics
import Foundation

func runWordsTests() {
    // MARK: In English

    expect(Words.table.isEmpty, "to begin with Doc Lock speaks English")
    expect(say("Lock Dock") == "Lock Dock", "English is said as it is written")
    expect(say("%1 (Main)", "left") == "left (Main)", "with what is put in, in its place")
    expect(say("“%1” is on %2, not %1", "A", "B") == "“A” is on B, not A", "as often as it is asked for")
    expect(say("%2 before %1", "one", "two") == "two before one", "in whatever order")
    expect(say("%1%2%3", "a", "b", "c") == "abc", "side by side")
    expect(say("%9", "1", "2", "3", "4", "5", "6", "7", "8", "nine") == "nine", "up to nine of them")

    // What is not a place for anything stays as it is written.
    expect(say("%1 and %3", "a", "b") == "a and %3", "a number with nothing to go with it stays")
    expect(say("%1", "") == "" && say("%1") == "%1", "nothing put in is nothing, and nothing to put in leaves the number")
    expect(say("%0 of %1", "a") == "%0 of a", "there is no nought")
    expect(say("100% of %1", "it") == "100% of it", "a percent sign before anything else is a percent sign")
    expect(say("%a %", "x") == "%a %" && say("50%") == "50%", "at the end too")
    expect(say("%%1", "x") == "%x", "and before another one")
    expect(say("%１", "x") == "%１", "only the ten plain digits count")
    expect(say("%1 and %2", "%2", "x") == "%2 and x", "what is put in is not read for more of them")
    expect(say("") == "", "nothing is nothing")

    expect(Words.key("Halves") == "Halves", "English marked for saying later is still that English")

    // MARK: In another language

    Words.table = ["Lock Dock": "Dock sperren", "%1 (Main)": "%1 (Haupt)", "%1 of %2": "%2 von %1",
                   "Halves": "Hälften", "Broken %1": "Kaputt %2 %1 %"]
    defer { Words.table = [:] }
    expect(say("Lock Dock") == "Dock sperren", "with a table, what is in it is said in its language")
    expect(say("%1 (Main)", "links") == "links (Haupt)", "with what is put in")
    expect(say("%1 of %2", "one", "two") == "two von one", "in the order that language wants it")
    expect(say("Snap Windows to Zones") == "Snap Windows to Zones", "and what is not in it, in English")
    expect(say("Broken %1", "x") == "Kaputt %2 x %", "a table that asks for more than there is cannot break anything")

    // A layout that comes with Doc Lock is named in that language; one that
    // someone made keeps the name they gave it.
    expect(ZoneLayout.halves.title == "Hälften" && ZoneLayout.halves.name == "Halves", "a preset's name is translated where it is shown")
    expect(ZoneLayout.thirds.title == "Thirds", "or not, if the table has no word for it")
    expect(ZoneLayout(id: "mine", name: "Halves", zones: []).title == "Halves", "a layout someone made is called what they called it")

    // MARK: Reading a table

    expect(Words.table(from: nil).isEmpty, "no file, no table")
    expect(Words.table(from: ["a", "b"]).isEmpty && Words.table(from: "words").isEmpty, "nor from a file that holds something else")
    expect(Words.table(from: NSDictionary(dictionary: ["A": "B", "C": 3, "D": ["E": "F"], "G": "H"])) == ["A": "B", "G": "H"],
           "only words for words are taken from one")
    expect(Words.table(from: [String: Any]()).isEmpty, "an empty file is an empty table")
}

func runUpdateTests() {
    let clock = Date(timeIntervalSinceReferenceDate: 800_000_000)
    func version(_ text: String) -> Version { Version(text) ?? Version("0")! }

    // MARK: Version numbers

    expect(Version("2.0")?.parts == [2, 0] && Version("2.0")?.description == "2.0", "a version is its numbers")
    expect(Version("v2.1.3")?.parts == [2, 1, 3] && Version("v2.1.3")?.description == "2.1.3", "with or without a v before it")
    expect(Version("7")?.parts == [7] && Version("1.2.3.4")?.parts == [1, 2, 3, 4], "from one number to four")
    expect(Version("02.010")?.description == "2.10", "written without leading noughts")
    expect(Version("99999")?.parts == [99999] && Version("0")?.parts == [0], "each of up to five digits")
    expect(Version.mostParts == 4, "four numbers at most")
    for wrong in ["", "v", "2.", ".2", "2..0", "1.2.3.4.5", "2.0-beta", "2.0 ", " 2.0", "2.a", "-2", "+2", "123456",
                  "vv2", "V2.0", "２.０", "2,0", "2.0\n", "latest", "v 2", "1e3", "0x10",
                  "2.+1", "2.-1", "٣", "2.²", "1\u{301}", "2/1", "2:1", "2.1_0", "2.\u{0}"] {
        expect(Version(wrong) == nil, "“\(wrong)” is not a version")
    }
    expect(Version("0123456789".prefix(5).description)?.parts == [1234] && Version("56789")?.parts == [56789],
           "every one of the ten digits is a digit")

    expect(version("2.0") < version("2.1") && version("2.1") > version("2.0"), "a later version is greater")
    expect(version("2.9") < version("2.10") && version("9.0") < version("10.0"), "by its numbers, not its letters")
    expect(version("1.9.9.9") < version("2") && version("2") < version("2.0.0.1"), "the first number that differs decides")
    expect(version("2.0.1") > version("2.0") && version("2.0") < version("2.0.1"), "a number left out counts as nought")
    expect(version("2") == version("2.0") && version("2.0") == version("2.0.0.0") && version("v2") == version("2"), "so 2 and 2.0 are one version")
    expect(!(version("2.0") < version("2")) && !(version("2") < version("2.0")), "neither of which is before the other")
    expect(version("2.0") != version("2.0.0.1") && version("2.1") != version("1.2"), "and versions that differ anywhere are not the same")
    expect(version("0.0.0.1") > version("0") && version("3") > version("2.99999.99999.99999"), "from the first number to the last")

    // MARK: Where to ask

    do {
        let feed = UpdateFeed(latest: "https://api.example.com/latest", page: "https://example.com/releases")
        expect(feed?.latest == URL(string: "https://api.example.com/latest") && feed?.page == URL(string: "https://example.com/releases"),
               "a place to ask and a page to show")
        expect(UpdateFeed(latest: nil, page: "https://example.com/releases") == nil
            && UpdateFeed(latest: "https://api.example.com/latest", page: nil) == nil, "both are needed")
        for wrong in ["http://example.com/latest", "ftp://example.com/x", "file:///Applications/Evil.app", "example.com/latest",
                      "https://", "https:///latest", "https://user@example.com/latest", "https://user:secret@example.com/latest",
                      "https://:secret@example.com/latest", "https://@example.com/latest", "https://:@example.com/latest",
                      "", "not an address", "HTTPS://example.com", "javascript:alert(1)", "x-apple.systempreferences:com.apple.preference"] {
            expect(UpdateFeed(latest: wrong, page: "https://example.com/releases") == nil, "“\(wrong)” is nowhere to ask")
            expect(UpdateFeed(latest: "https://api.example.com/latest", page: wrong) == nil, "and “\(wrong)” no page to show")
        }
    }

    // MARK: What an answer means

    do {
        func outcome(_ answer: String?, current: String = "2.0") -> UpdateOutcome {
            UpdateCheck.outcome(of: answer.map { Data($0.utf8) }, current: version(current))
        }
        expect(outcome(#"{"tag_name":"v2.1","name":"Doc Lock 2.1","body":"What is new"}"#) == .available(version("2.1")),
               "a later release is a newer version")
        expect(outcome(#"{"tag_name":"2.1"}"#) == .available(version("2.1")), "however its tag is written")
        expect(outcome(#"{"tag_name":"v2.0"}"#) == .upToDate && outcome(#"{"tag_name":"v2.0.0"}"#) == .upToDate, "the same release is not")
        expect(outcome(#"{"tag_name":"v1.9"}"#) == .upToDate, "nor an earlier one")
        expect(outcome(#"{"tag_name":"v2.0"}"#, current: "1.0") == .available(version("2.0")), "it depends on what is running")
        expect(outcome(#"{"tag_name":"v2.1","draft":true}"#) == .upToDate, "a release that is still a draft is not offered")
        expect(outcome(#"{"tag_name":"v2.1","prerelease":true}"#) == .upToDate, "nor one put out for trying")
        expect(outcome(#"{"tag_name":"v2.1","draft":false,"prerelease":false}"#) == .available(version("2.1")), "one that is neither is")
        expect(outcome(#"{"tag_name":"v2.1","draft":"yes","prerelease":null}"#) == .available(version("2.1")),
               "and so is one that says something else about it")

        expect(outcome(nil) == .failed, "no answer is a failure")
        for wrong in ["", "not json", "[]", #"["v2.1"]"#, "{}", #"{"name":"v2.1"}"#, #"{"tag_name":2.1}"#, #"{"tag_name":null}"#,
                      #"{"tag_name":"release-2"}"#, #"{"tag_name":"2.1; rm -rf"}"#, #"{"tag_name":"v2.1","#, "\"v2.1\"", "null"] {
            expect(outcome(wrong) == .failed, "an answer that makes no sense is a failure: \(wrong)")
        }
        expect(outcome(#"{"tag_name":"nonsense","draft":true}"#) == .failed, "a draft with no version to its name included")

        // Too long to be an answer.
        expect(UpdateCheck.longestAnswer == 1 << 20, "an answer of up to a mebibyte is read")
        let short = #"{"tag_name":"v2.1"}"#
        let padded = Data(short.utf8) + Data(repeating: 0x20, count: UpdateCheck.longestAnswer - short.utf8.count)
        expect(UpdateCheck.outcome(of: padded, current: version("2.0")) == .available(version("2.1")), "one exactly that long still is")
        expect(UpdateCheck.outcome(of: padded + Data([0x20]), current: version("2.0")) == .failed, "one byte more and it is not read at all")
    }

    // MARK: When to look

    expect(UpdateCheck.day == 86_400, "a day is this many seconds")
    expect(UpdateFrequency.allCases == [.daily, .weekly, .monthly, .never], "how often to look is one of these, in the order they are offered in")
    expect(UpdateFrequency.allCases.map(\.interval) == [86_400, 604_800, 2_592_000, nil],
           "a day, a week or thirty days from one look to the next, or no looks at all: \(UpdateFrequency.allCases.map(\.interval))")
    expect(UpdateFrequency.allCases.map(\.title) == ["Daily", "Weekly", "Monthly", "Never"], "each is called what it is")
    expect(UpdateFrequency.allCases.map(\.rawValue) == ["daily", "weekly", "monthly", "never"] && UpdateFrequency(rawValue: "hourly") == nil,
           "and kept under a name of its own")
    expect(UpdateCheck.isDue(.daily, last: nil, now: clock), "having never looked, it is time")
    expect(!UpdateCheck.isDue(.daily, last: clock, now: clock) && !UpdateCheck.isDue(.daily, last: clock, now: clock.addingTimeInterval(86_399)),
           "not again within the day")
    expect(UpdateCheck.isDue(.daily, last: clock, now: clock.addingTimeInterval(86_400)), "a day later it is")
    expect(UpdateCheck.isDue(.daily, last: clock, now: clock.addingTimeInterval(-1)), "and at once if the clock has been set back")
    let noTime = Date(timeIntervalSinceReferenceDate: .nan)
    expect(UpdateCheck.isDue(.daily, last: noTime, now: clock), "a time that is no time at all is no reason to wait either")
    // Less often than that.
    for (frequency, wait) in [(UpdateFrequency.weekly, 604_800.0), (.monthly, 2_592_000.0)] {
        expect(UpdateCheck.isDue(frequency, last: nil, now: clock), "\(frequency): having never looked, it is time")
        expect(!UpdateCheck.isDue(frequency, last: clock, now: clock) && !UpdateCheck.isDue(frequency, last: clock, now: clock.addingTimeInterval(wait - 1)),
               "\(frequency): not again within \(Int(wait)) seconds")
        expect(UpdateCheck.isDue(frequency, last: clock, now: clock.addingTimeInterval(wait)), "\(frequency): but once they have passed")
        expect(UpdateCheck.isDue(frequency, last: clock, now: clock.addingTimeInterval(-1)) && UpdateCheck.isDue(frequency, last: noTime, now: clock),
               "\(frequency): and at once if there is no telling how long it has been")
    }
    // And not at all.
    expect(!UpdateCheck.isDue(.never, last: nil, now: clock) && !UpdateCheck.isDue(.never, last: clock, now: clock.addingTimeInterval(1e9))
        && !UpdateCheck.isDue(.never, last: clock, now: clock.addingTimeInterval(-1)) && !UpdateCheck.isDue(.never, last: noTime, now: clock),
           "for someone who wants it never done, it is never time")

    // After a look that failed.
    expect(UpdateCheck.firstRetry == 3_600, "an hour is waited after the first look that fails")
    let daily = { UpdateCheck.retryDelay(after: $0, every: 86_400) }
    expect((1...7).map(daily) == [3_600, 7_200, 14_400, 28_800, 57_600, 86_400, 86_400],
           "then twice as long each time, up to the day: \((1...7).map(daily))")
    expect(daily(16) == 86_400 && daily(.max) == 86_400, "and never longer, however many fail")
    expect(daily(0) == 1_800 && daily(.min) == 0, "a count that makes no sense makes for a short wait, and breaks nothing")
    let weekly = { UpdateCheck.retryDelay(after: $0, every: 604_800) }
    expect((1...5).map(weekly) == (1...5).map(daily) && (6...10).map(weekly) == [115_200, 230_400, 460_800, 604_800, 604_800],
           "with a week between looks the wait starts the same and goes on doubling up to the week: \((6...10).map(weekly))")
    let monthly = { UpdateCheck.retryDelay(after: $0, every: 2_592_000) }
    expect(monthly(10) == 1_843_200 && monthly(11) == 2_592_000 && monthly(16) == 2_592_000, "and with thirty days, up to those")
    let dayBefore = clock.addingTimeInterval(-200_000)
    for (failures, wait) in [(1, 3_600.0), (2, 7_200.0), (6, 86_400.0)] {
        expect(!UpdateCheck.isDue(.daily, last: dayBefore, failed: clock, failures: failures, now: clock)
            && !UpdateCheck.isDue(.daily, last: nil, failed: clock, failures: failures, now: clock.addingTimeInterval(wait - 1)),
               "after \(failures) failed in a row, not again within \(Int(wait)) seconds")
        expect(UpdateCheck.isDue(.daily, last: dayBefore, failed: clock, failures: failures, now: clock.addingTimeInterval(wait))
            && UpdateCheck.isDue(.daily, last: nil, failed: clock, failures: failures, now: clock.addingTimeInterval(wait)),
               "but once they have passed")
    }
    for (failures, wait) in [(1, 3_600.0), (7, 230_400.0), (9, 604_800.0), (16, 604_800.0)] {
        expect(!UpdateCheck.isDue(.weekly, last: nil, failed: clock, failures: failures, now: clock.addingTimeInterval(wait - 1))
            && UpdateCheck.isDue(.weekly, last: nil, failed: clock, failures: failures, now: clock.addingTimeInterval(wait)),
               "looking weekly, after \(failures) failed in a row it is \(Int(wait)) seconds")
    }
    expect(!UpdateCheck.isDue(.monthly, last: nil, failed: clock, failures: 16, now: clock.addingTimeInterval(2_591_999))
        && UpdateCheck.isDue(.monthly, last: nil, failed: clock, failures: 16, now: clock.addingTimeInterval(2_592_000)),
           "and looking monthly, thirty days at the most")
    expect(UpdateCheck.isDue(.daily, last: nil, failed: clock, failures: 3, now: clock.addingTimeInterval(-1))
        && UpdateCheck.isDue(.daily, last: nil, failed: noTime, failures: 3, now: clock),
           "a failure in the future or at no time at all is no reason to wait")
    expect(!UpdateCheck.isDue(.daily, last: clock, failed: dayBefore, failures: 1, now: clock.addingTimeInterval(86_399)),
           "and a look that got its answer is waited a day after, whatever failed before it")
    expect(!UpdateCheck.isDue(.never, last: nil, failed: clock, failures: 1, now: clock.addingTimeInterval(1e9)),
           "none of which brings a look to someone who wants none")

    // MARK: What to tell the person

    do {
        expect(UpdateNotice(.available(version("2.1")), current: version("2.0")) == nil,
               "a newer version is not told of in a few words: it has a window of its own")
        let current = UpdateNotice(.upToDate, current: version("2.0"))
        expect(current?.title == "Doc Lock is up to date" && current?.detail == "Version 2.0 is the newest there is.",
               "being up to date is said: \(String(describing: current))")
        let failed = UpdateNotice(.failed, current: version("2.0"))
        expect(failed?.title == "Couldn’t check for updates"
            && failed?.detail == "No answer came, or none that could be read. Check that this Mac is online and try again later.",
               "and so is failing to find out: \(String(describing: failed))")
    }

    // MARK: Looking

    /// A checker whose questions the test answers.
    final class Bench {
        let preferences = Preferences(defaults: scratchDefaults())
        var clock = Date(timeIntervalSinceReferenceDate: 800_000_000)
        var asked: [URL] = []
        var answers: [(Data?) -> Void] = []
        var changes = 0
        var logged: [String] = []
        var checker: UpdateChecker?

        init(feed: Bool = true, current: String? = "2.0") {
            let checker = UpdateChecker(
                feed: feed ? UpdateFeed(latest: "https://api.example.com/latest", page: "https://example.com/releases") : nil,
                current: current.flatMap(Version.init), preferences: preferences,
                fetch: { [unowned self] url, completion in
                    self.asked.append(url)
                    self.answers.append(completion)
                },
                now: { [unowned self] in self.clock })
            checker.onChange = { [unowned self] in self.changes += 1 }
            checker.log = { [unowned self] in self.logged.append($0) }
            self.checker = checker
        }

        var c: UpdateChecker { checker! }

        func answer(_ text: String?) {
            answers.removeFirst()(text.map { Data($0.utf8) })
        }
    }

    do {
        let bench = Bench()
        expect(bench.c.isOffered && bench.c.newer == nil, "built with a place to ask, updates are offered; none is known yet")
        expect(bench.c.feed?.page == URL(string: "https://example.com/releases") && bench.c.current == version("2.0"),
               "it knows the page to show and the version it is")
        var heard: [UpdateOutcome] = []
        expect(bench.c.check { heard.append($0) }, "a look is made")
        expect(bench.asked == [URL(string: "https://api.example.com/latest")!], "looking asks the one address")
        expect(heard.isEmpty && bench.changes == 0, "and says nothing until the answer comes")
        expect(bench.c.check { heard.append($0) }, "a second look counts as made")
        bench.c.checkIfDue()
        expect(bench.asked.count == 1, "asked again meanwhile, it waits for the answer already on its way")

        bench.clock = bench.clock.addingTimeInterval(2)
        bench.answer(#"{"tag_name":"v2.1"}"#)
        expect(heard == [.available(version("2.1")), .available(version("2.1"))], "everyone who asked hears how it came out: \(heard)")
        expect(bench.c.newer == version("2.1") && bench.preferences.availableVersion == "2.1", "the newer version is remembered")
        expect(bench.preferences.lastUpdateCheck == bench.clock, "with when it was found")
        expect(bench.changes == 1 && bench.logged == ["Update check: version 2.1 is available"], "the menu is told, and the log: \(bench.logged)")

        // The next look finds nothing newer after all.
        bench.clock = bench.clock.addingTimeInterval(100)
        bench.c.check { heard.append($0) }
        expect(bench.asked.count == 2, "once answered, the next look asks again")
        bench.answer(#"{"tag_name":"v2.0"}"#)
        expect(heard.last == .upToDate && bench.c.newer == nil && bench.preferences.availableVersion == nil,
               "when there is nothing newer, what was remembered is forgotten")
        expect(bench.preferences.lastUpdateCheck == bench.clock && bench.changes == 2 && bench.logged.last == "Update check: up to date",
               "and that look is noted too")
    }
    do {
        // No answer.
        let bench = Bench()
        bench.preferences.availableVersion = "2.1"
        var heard: [UpdateOutcome] = []
        bench.c.check { heard.append($0) }
        let answer = bench.answers[0]
        bench.answer(nil)
        expect(heard == [.failed] && bench.changes == 1, "a look that gets no answer says so")
        expect(bench.preferences.lastUpdateCheck == nil, "and does not count as having looked")
        expect(bench.preferences.lastUpdateFailure == bench.clock && bench.preferences.updateFailures == 1, "but as having failed, and when")
        expect(bench.c.newer == version("2.1"), "nor does it forget what was found before")
        expect(bench.logged == ["Update check: no answer that could be read"], "the log says so: \(bench.logged)")
        answer(Data(#"{"tag_name":"v2.2"}"#.utf8))
        expect(heard.count == 1 && bench.changes == 1 && bench.c.newer == version("2.1"), "an answer given twice is heard once")
    }
    do {
        // The person asks, and is told once however often they ask.
        let bench = Bench()
        var told: [UpdateOutcome] = []
        bench.c.onAnswer = { told.append($0) }
        bench.c.ask()
        expect(bench.asked.count == 1 && told.isEmpty, "asked by the person, it looks, and says nothing until the answer comes")
        bench.c.ask()
        bench.c.ask()
        expect(bench.asked.count == 1, "asked again meanwhile, it does not look again")
        bench.answer(#"{"tag_name":"v2.1"}"#)
        expect(told == [.available(version("2.1"))], "and the person is told once how it came out: \(told)")
        bench.c.ask()
        expect(bench.asked.count == 2, "once told, they can ask again")
        bench.answer(nil)
        expect(told == [.available(version("2.1")), .failed], "and are told again, of a look that failed too")

        // A look Doc Lock is making by itself when the person asks.
        bench.preferences.updateFrequency = .daily
        bench.clock = bench.clock.addingTimeInterval(86_400 * 2)
        bench.c.checkIfDue()
        expect(bench.asked.count == 3, "a look made unasked is under way")
        bench.c.ask()
        expect(bench.asked.count == 3, "the person asking then waits for its answer")
        bench.answer(#"{"tag_name":"v2.0"}"#)
        expect(told.count == 3 && told.last == .upToDate, "and is told that one")
        // And one made by itself tells nobody.
        bench.clock = bench.clock.addingTimeInterval(86_400 * 2)
        bench.c.checkIfDue()
        bench.answer(#"{"tag_name":"v2.0"}"#)
        expect(bench.asked.count == 4 && told.count == 3, "a look nobody asked for is answered to nobody")

        // An answer that comes at once, before the asking is over.
        let quick = UpdateChecker(feed: UpdateFeed(latest: "https://api.example.com/latest", page: "https://example.com/releases"),
                                  current: version("2.0"), preferences: bench.preferences,
                                  fetch: { _, completion in completion(Data(#"{"tag_name":"v2.0"}"#.utf8)) }, now: { bench.clock })
        var quickly = 0
        quick.onAnswer = { _ in quickly += 1 }
        quick.ask()
        quick.ask()
        expect(quickly == 2, "an answer that comes at once leaves the person free to ask again: \(quickly)")
    }
    do {
        // What was found is only worth saying while it is newer.
        let bench = Bench()
        for (found, newer) in [("2.1", true), ("v3", true), ("2.0", false), ("1.9", false), ("nonsense", false), ("", false)] {
            bench.preferences.availableVersion = found
            expect((bench.c.newer != nil) == newer, "“\(found)” remembered is \(newer ? "" : "not ")a newer version than 2.0")
        }
    }
    do {
        // Built with nowhere to ask, or not knowing its own version.
        for bench in [Bench(feed: false), Bench(current: nil), Bench(current: "nonsense")] {
            bench.preferences.availableVersion = "9.9"
            bench.preferences.updateFrequency = .daily
            var heard = 0
            expect(!bench.c.check { _ in heard += 1 }, "with nowhere to ask, no look is made")
            bench.c.checkIfDue()
            expect(!bench.c.isOffered && bench.c.newer == nil, "without a place to ask or a version to compare, nothing is offered")
            expect(bench.asked.isEmpty && heard == 0 && bench.changes == 0, "and nothing is asked")
            // Nor is the person kept waiting for an answer that cannot come.
            bench.c.onAnswer = { _ in heard += 1 }
            bench.c.ask()
            bench.c.ask()
            expect(bench.asked.isEmpty && heard == 0, "asked by the person, it still asks nothing, and says nothing")
        }
    }
    do {
        // With no choice made it looks by itself, and daily: when it starts
        // for the first time, having never looked, and a day after each look.
        let bench = Bench()
        bench.c.checkIfDue()
        expect(bench.asked.count == 1, "with no choice made, Doc Lock looks by itself the first time it is asked whether to")
        bench.answer(#"{"tag_name":"v2.0"}"#)
        bench.clock = bench.clock.addingTimeInterval(86_399)
        bench.c.checkIfDue()
        expect(bench.asked.count == 1, "not again within the day")
        bench.clock = bench.clock.addingTimeInterval(1)
        bench.c.checkIfDue()
        expect(bench.asked.count == 2, "and again once the day has passed")
    }
    do {
        // By itself, as often as the person wants it, and not if they do not.
        let bench = Bench()
        bench.preferences.updateFrequency = .never
        bench.c.checkIfDue()
        expect(bench.asked.isEmpty, "told never to, Doc Lock does not look by itself")
        bench.preferences.updateFrequency = .daily
        bench.c.checkIfDue()
        expect(bench.asked.count == 1, "asked to, it looks")
        bench.answer(#"{"tag_name":"v2.0"}"#)
        bench.clock = bench.clock.addingTimeInterval(86_399)
        bench.c.checkIfDue()
        expect(bench.asked.count == 1, "not again within the day")
        bench.clock = bench.clock.addingTimeInterval(1)
        bench.c.checkIfDue()
        expect(bench.asked.count == 2, "a day later it looks again")

        // A look that fails is tried again, but not at once.
        bench.answer(nil)
        bench.c.checkIfDue()
        bench.clock = bench.clock.addingTimeInterval(3_599)
        bench.c.checkIfDue()
        expect(bench.asked.count == 2, "after a look that failed it does not look again within the hour")
        bench.clock = bench.clock.addingTimeInterval(1)
        bench.c.checkIfDue()
        expect(bench.asked.count == 3, "an hour later it does")
        bench.answer(nil)
        expect(bench.preferences.updateFailures == 2 && bench.preferences.lastUpdateFailure == bench.clock, "a second failure is counted")
        bench.clock = bench.clock.addingTimeInterval(7_199)
        bench.c.checkIfDue()
        expect(bench.asked.count == 3, "and waited two hours after")
        // Asked for by the person, it looks whenever that is.
        bench.c.check { _ in }
        expect(bench.asked.count == 4, "a look the person asks for waits for nothing")
        bench.answer(#"{"tag_name":"v2.0"}"#)
        expect(bench.preferences.updateFailures == 0 && bench.preferences.lastUpdateFailure == nil
            && bench.preferences.lastUpdateCheck == bench.clock, "a look that gets its answer wipes the failures out")
        bench.clock = bench.clock.addingTimeInterval(86_399)
        bench.c.checkIfDue()
        expect(bench.asked.count == 4, "and is waited a day after like any other")

        bench.preferences.updateFrequency = .never
        bench.clock = bench.clock.addingTimeInterval(1_000_000)
        bench.c.checkIfDue()
        expect(bench.asked.count == 4, "told never to, it stops")

        // Less often than daily.
        bench.preferences.updateFrequency = .weekly
        bench.c.checkIfDue()
        expect(bench.asked.count == 5, "told to look weekly, with the last look longer ago than that, it looks at once")
        bench.answer(#"{"tag_name":"v2.0"}"#)
        bench.clock = bench.clock.addingTimeInterval(604_799)
        bench.c.checkIfDue()
        expect(bench.asked.count == 5, "and not again within the week")
        bench.clock = bench.clock.addingTimeInterval(1)
        bench.c.checkIfDue()
        expect(bench.asked.count == 6, "a week later it does")
        bench.answer(#"{"tag_name":"v2.0"}"#)
        bench.preferences.updateFrequency = .monthly
        bench.clock = bench.clock.addingTimeInterval(2_591_999)
        bench.c.checkIfDue()
        expect(bench.asked.count == 6, "told to look monthly, not again within thirty days")
        bench.clock = bench.clock.addingTimeInterval(1)
        bench.c.checkIfDue()
        expect(bench.asked.count == 7, "and then it does")
        bench.answer(#"{"tag_name":"v2.0"}"#)
        // A look that is put off by one choice is due by another.
        bench.clock = bench.clock.addingTimeInterval(172_800)
        bench.c.checkIfDue()
        expect(bench.asked.count == 7, "two days on, a monthly look is a long way off")
        bench.preferences.updateFrequency = .weekly
        bench.c.checkIfDue()
        expect(bench.asked.count == 7, "and so is a weekly one")
        bench.preferences.updateFrequency = .daily
        bench.c.checkIfDue()
        expect(bench.asked.count == 8, "a daily one is due")
    }
    do {
        // A place that never answers, asked at launch and every hour after,
        // as the app does.
        let bench = Bench()
        bench.preferences.updateFrequency = .daily
        var hours: [Int] = []
        for hour in 0...240 {
            bench.c.checkIfDue()
            if !bench.answers.isEmpty {
                hours.append(hour)
                bench.answer(nil)
            }
            bench.clock = bench.clock.addingTimeInterval(3_600)
        }
        expect(hours == [0, 1, 3, 7, 15, 31, 55, 79, 103, 127, 151, 175, 199, 223],
               "a place that cannot answer is asked five times in the first day and once a day after: \(hours)")
        expect(bench.preferences.updateFailures == 14, "each failure being counted")
        for _ in 0..<10 { bench.c.check { _ in }; bench.answer(nil) }
        expect(bench.preferences.updateFailures == 16 && Preferences.mostUpdateFailures == 16, "up to sixteen")
    }
    for (frequency, expected) in [(UpdateFrequency.weekly, [0, 1, 3, 7, 15, 31, 63, 127, 255, 423, 591]),
                                  (.monthly, [0, 1, 3, 7, 15, 31, 63, 127, 255, 511, 1_023, 1_743, 2_463]),
                                  (.never, [])] {
        // The same place, by someone who has Doc Lock look less often.
        let bench = Bench()
        bench.preferences.updateFrequency = frequency
        var hours: [Int] = []
        for hour in 0...2_500 where hour <= (expected.last ?? 0) + 100 {
            bench.c.checkIfDue()
            if !bench.answers.isEmpty {
                hours.append(hour)
                bench.answer(nil)
            }
            bench.clock = bench.clock.addingTimeInterval(3_600)
        }
        expect(hours == expected, "looking \(frequency), it is asked after twice as long each time, up to the time between looks, and then that often: \(hours)")
    }
    do {
        // Gone before the answer comes.
        let bench = Bench()
        var heard = 0
        bench.c.check { _ in heard += 1 }
        bench.checker = nil
        bench.answer(#"{"tag_name":"v2.1"}"#)
        expect(heard == 0 && bench.changes == 0 && bench.preferences.availableVersion == nil, "a checker that is gone makes nothing of a late answer")
    }
    do {
        // Nobody listening.
        let preferences = Preferences(defaults: scratchDefaults())
        var answers: [(Data?) -> Void] = []
        let checker = UpdateChecker(feed: UpdateFeed(latest: "https://a.example/l", page: "https://a.example/p"), current: Version("2.0"),
                                    preferences: preferences, fetch: { _, completion in answers.append(completion) }, now: { clock })
        checker.check { _ in }
        answers[0](Data(#"{"tag_name":"v2.1"}"#.utf8))
        expect(checker.newer == version("2.1"), "a checker with nobody listening still finds what there is to find")
    }
}

func runDiagnosticsTests() {
    var clock = Date(timeIntervalSinceReferenceDate: 800_000_000)
    let left = sideBySide["left"], right = sideBySide["right"]

    expect(Diagnostics.capacity == 200 && Diagnostics.longest == 200, "two hundred lines of two hundred characters are kept")

    do {
        let diagnostics = Diagnostics(now: { clock })
        expect(diagnostics.lines.isEmpty, "to begin with nothing is noted")
        expect(diagnostics.report(heading: ["Doc Lock 2.0 (3)"]) == "Doc Lock 2.0 (3)\n---\nNothing has been noted yet.\n",
               "and a report says so: \(diagnostics.report(heading: ["Doc Lock 2.0 (3)"]))")

        diagnostics.note("Started")
        clock = clock.addingTimeInterval(65)
        diagnostics.note("Snapped a window into display 1, zone 2")
        diagnostics.note("Snapped a window into display 1, zone 2")
        expect(diagnostics.lines.map(\.text) == ["Started", "Snapped a window into display 1, zone 2", "Snapped a window into display 1, zone 2"],
               "what happens is noted each time it happens")
        expect(diagnostics.lines.map(\.time) == [clock.addingTimeInterval(-65), clock, clock], "with the time")

        // How things stand is noted when it changes.
        diagnostics.note("Dock: on display 1", subject: "dock")
        diagnostics.note("Dock: on display 1", subject: "dock")
        diagnostics.note("Dock: on display 1", subject: "displays")
        diagnostics.note("Dock: on display 2", subject: "dock")
        diagnostics.note("Dock: on display 1", subject: "dock")
        expect(diagnostics.lines.dropFirst(3).map(\.text) == ["Dock: on display 1", "Dock: on display 1", "Dock: on display 2", "Dock: on display 1"],
               "a line on a subject is left out if it says what the last one on that subject said: \(diagnostics.lines.dropFirst(3).map(\.text))")
        diagnostics.note("Dock: on display 1")
        expect(diagnostics.lines.count == 8, "a line on no subject is never left out")

        let report = diagnostics.report(heading: ["Doc Lock 2.0 (3)", "macOS 15"])
        expect(report.hasPrefix("Doc Lock 2.0 (3)\nmacOS 15\n---\n2026-05-09T06:13:20Z  Started\n2026-05-09T06:14:25Z  Snapped a window into display 1, zone 2\n"),
               "a report is the heading, then each line with its time, in one time zone for everyone: \(report)")
        expect(report.hasSuffix("2026-05-09T06:14:25Z  Dock: on display 1\n") && report.split(separator: "\n").count == 11,
               "down to the last")
    }
    do {
        // A line is one line, and not too long.
        let diagnostics = Diagnostics(now: { clock })
        diagnostics.note("one\ntwo\r\nthree\n")
        diagnostics.note("\n")
        diagnostics.note(String(repeating: "x", count: 250))
        diagnostics.note(String(repeating: "y", count: 200))
        expect(diagnostics.lines[0].text == "one two three" && diagnostics.lines[1].text.isEmpty, "a line is one line, whatever it was given")
        expect(diagnostics.lines[2].text == String(repeating: "x", count: 200), "the rest of a long one is cut off")
        expect(diagnostics.lines[3].text.count == 200, "and one just short enough is kept whole")
    }
    do {
        // Only so many are kept.
        let diagnostics = Diagnostics(now: { clock })
        for number in 1...200 { diagnostics.note("line \(number)") }
        expect(diagnostics.lines.count == 200 && diagnostics.lines.first?.text == "line 1", "two hundred lines are all kept")
        diagnostics.note("line 201")
        expect(diagnostics.lines.count == 200 && diagnostics.lines.first?.text == "line 2" && diagnostics.lines.last?.text == "line 201",
               "one more, and the oldest goes")
    }

    // MARK: What a report says of the Mac

    expect(Diagnostics.describe([]) == "Displays: none", "no displays")
    expect(Diagnostics.describe([left, right]) == "Displays: 1: 1920 × 1080 at (0, 0), main; 2: 1920 × 1080 at (1920, 0)",
           "displays by their place, size and position, and no name: \(Diagnostics.describe([left, right]))")
    let odd = Display(id: 9, uuid: "secret-uuid", name: "Someone’s iPad", bounds: CGRect(x: -1366.4, y: -20.5, width: 1366.4, height: 1024.5), isMain: false)
    expect(Diagnostics.describe([odd]) == "Displays: 1: 1366 × 1025 at (-1366, -21)", "in whole points: \(Diagnostics.describe([odd]))")

    do {
        let preferences = Preferences(defaults: scratchDefaults())
        expect(Diagnostics.describe(preferences, layoutsMade: 0)
            == "Settings: lock on, snap on with shift, other buttons off, zones on every display, gap 0, margin 0, restore size on, put back on, apps left alone 0, layouts made 0, update checks daily",
               "how Doc Lock is set up to begin with: \(Diagnostics.describe(preferences, layoutsMade: 0))")
        preferences.lockEnabled = false
        preferences.snapEnabled = false
        preferences.snapModifier = .command
        preferences.otherButtonToggles = true
        preferences.pointerDisplayOnly = true
        preferences.zoneSpacing = ZoneSpacing(gap: 8, margin: 24)
        preferences.restoresSize = false
        preferences.putsWindowsBack = false
        preferences.snapExclusions = [ExcludedApp(id: "com.example.editor", name: "Private Editor")]
        preferences.updateFrequency = .weekly
        let described = Diagnostics.describe(preferences, layoutsMade: 3)
        expect(described == "Settings: lock off, snap off with command, other buttons on, zones on the pointer’s display, gap 8, margin 24, restore size off, put back off, apps left alone 1, layouts made 3, update checks weekly",
               "and as it was changed: \(described)")
        expect(!described.contains("Editor") && !described.contains("example"), "of the apps left alone, only how many")
    }

    // MARK: How the Dock stands

    do {
        let bench = KeeperBench([left, right], dockOn: left)
        expect(bench.k.summary == "Dock: access missing, lock on, displays 0, not found, kept at the bottom, chosen display none",
               "before it has looked the keeper knows nothing: \(bench.k.summary)")
        bench.k.start()
        expect(bench.k.summary == "Dock: access granted, lock on, displays 2, at the bottom of display 1, chosen display 1",
               "a Dock held where it belongs: \(bench.k.summary)")
        expect(!bench.k.summary.contains("left") && !bench.k.summary.contains("uuid"), "displays are named by their place alone")

        // It gets away, and cannot be brought back.
        bench.wait(5)
        bench.mac.dockDisplay = right
        bench.k.refresh(mayPush: false)
        expect(bench.k.summary.hasSuffix("at the bottom of display 2, chosen display 1, to be moved, ready"), "a Dock that got away: \(bench.k.summary)")
        bench.k.refresh()
        expect(bench.k.summary.hasSuffix("chosen display 1, being moved"), "being pushed back: \(bench.k.summary)")
        for _ in 0..<2 {
            bench.finishPush()
            bench.wait(4)
            bench.k.refresh()
        }
        bench.finishPush()
        expect(bench.k.summary.hasSuffix("chosen display 1, gave up moving it"), "given up on: \(bench.k.summary)")
    }
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        bench.k.start()
        bench.mac.dockDisplay = right
        bench.mac.secondsSinceInput = 0
        bench.k.refresh()
        expect(bench.k.summary.hasSuffix("to be moved, waiting"), "waiting for the Mac to be idle: \(bench.k.summary)")
        bench.mac.sessionActive = false
        bench.k.refresh()
        expect(bench.k.summary.hasSuffix("to be moved, not now"), "waiting for something else: \(bench.k.summary)")
    }
    do {
        // A Dock at the left, where the chosen display's side is covered.
        let bench = KeeperBench([left, right], dockOn: left)
        bench.mac.dockEdge = .left
        bench.k.start()
        bench.k.keepDock(onDisplay: right.uuid)
        expect(bench.k.summary == "Dock: access granted, lock on, displays 2, at the left of display 1, chosen display 2, cannot be moved",
               "one that cannot be moved: \(bench.k.summary)")
    }
    do {
        // The chosen display unplugged, the lock off, the Dock not found or
        // on a display that is not listed, and no tap to be had.
        let bench = KeeperBench([left, right], dockOn: nil)
        bench.preferences.anchorUUID = "uuid-9"
        bench.preferences.lockEnabled = false
        bench.mac.dockEdge = .right
        bench.k.start()
        expect(bench.k.summary == "Dock: access granted, lock off, displays 2, not found, kept at the right, chosen display disconnected",
               "a Dock that cannot be found, and a display that is away: \(bench.k.summary)")
        bench.mac.dockDisplay = display(7, "stranger", x: 5000, y: 0, w: 800, h: 600)
        bench.k.refresh()
        expect(bench.k.summary.contains("at the right of display ?"), "a display that is not among those listed has no place: \(bench.k.summary)")

        let broken = KeeperBench([left, right], dockOn: left)
        broken.dockGuard.works = false
        broken.k.start()
        expect(broken.k.summary == "Dock: access granted, lock on, displays 2, at the bottom of display 1, chosen display 1, no event tap",
               "and a tap that could not be had: \(broken.k.summary)")
    }
}

func runSetupTests() {
    let needed = SetupModel.content(trusted: false, tapFailed: false)
    expect(needed.heading == "Doc Lock needs Accessibility access" && needed.button == "Open Accessibility Settings…" && needed.opensSettings,
           "without access the window asks for it, and leads to the settings")
    expect(needed.body.count == 3 && needed.body[1] == "It watches the mouse and the modifier keys, and never sees what you type.",
           "and says what the access is for, and what it is not: \(needed.body)")
    expect(SetupModel.content(trusted: false, tapFailed: true) == needed, "while access is missing nothing else matters")

    let failed = SetupModel.content(trusted: true, tapFailed: true)
    expect(failed.heading == "Doc Lock could not start" && failed.button == "Open Accessibility Settings…" && failed.opensSettings,
           "with access that does not work it says so, and leads to the settings too")
    expect(failed.body.count == 2 && failed.body[1].contains("turn Doc Lock off and on again"), "with what to try: \(failed.body)")

    let ready = SetupModel.content(trusted: true, tapFailed: false)
    expect(ready == SetupContent(heading: "Doc Lock is ready", body: ["Doc Lock has the access it needs. You can close this window."],
                                 button: "Done", opensSettings: false), "with access that works there is nothing left to do: \(ready)")
}

func runPreferencesTests() {
    // MARK: Apps left alone

    let editor = ExcludedApp(id: "com.example.editor", name: "Editor")
    let browser = ExcludedApp(id: "com.example.browser", name: "Browser")
    expect(ExcludedApp.most == 200 && ExcludedApp.longestID == 255 && ExcludedApp.longestName == 100, "how much is kept about apps left alone")
    expect(ExcludedApp.sound([editor, browser]) == [editor, browser], "a list Doc Lock saved is kept as it is")
    expect(ExcludedApp.sound([editor, ExcludedApp(id: "", name: "Nameless"), browser, ExcludedApp(id: editor.id, name: "Again")]) == [editor, browser],
           "an app with no identifier, or listed before, is left out")
    let longID = String(repeating: "a", count: 255)
    expect(ExcludedApp.sound([ExcludedApp(id: longID, name: "Long"), ExcludedApp(id: longID + "a", name: "Longer")])
        == [ExcludedApp(id: longID, name: "Long")], "as is one whose identifier is too long to be one")
    let longName = String(repeating: "n", count: 150)
    expect(ExcludedApp.sound([ExcludedApp(id: "a", name: longName)]) == [ExcludedApp(id: "a", name: String(repeating: "n", count: 100))],
           "a name is cut to length")
    let many = (1...205).map { ExcludedApp(id: "app.\($0)", name: "App \($0)") }
    expect(ExcludedApp.sound(many) == Array(many.prefix(200)), "and only so many are kept")
    expect(ExcludedApp.sound([]).isEmpty, "none is none")

    // MARK: How long what is saved may be

    do {
        // Text is measured in UTF-16 units: a letter is one, most pictures two.
        expect("Doc Lock".cut(to: 8) == "Doc Lock" && "Doc Lock".cut(to: 100) == "Doc Lock", "text within the length is kept whole")
        expect("Doc Lock".cut(to: 7) == "Doc Loc" && "Doc Lock".cut(to: 1) == "D", "longer text is cut to it")
        expect("Doc Lock".cut(to: 0).isEmpty && "".cut(to: 5).isEmpty, "to nothing, if that is the length")
        let pictures = String(repeating: "🔒", count: 6)
        expect(pictures.utf16.count == 12 && pictures.cut(to: 12) == pictures, "a picture counts for two")
        expect(pictures.cut(to: 10) == String(repeating: "🔒", count: 5), "so fewer of them fit")
        expect(pictures.cut(to: 9) == String(repeating: "🔒", count: 4) && "ab🔒".cut(to: 3) == "ab", "and none is cut in half")
        expect("e\u{301}e\u{301}".cut(to: 3) == "e\u{301}", "nor is a letter parted from its accent")
        expect("a🔒b".cut(to: 2) == "a", "what comes after a character that does not fit is not taken instead")

        let defaults = scratchDefaults()
        defaults.set("four", forKey: "text")
        expect(defaults.string("text", atMost: 4) == "four" && defaults.string("text", atMost: 5) == "four", "saved text within the length is read")
        expect(defaults.string("text", atMost: 3) == nil, "longer text was not saved by Doc Lock, and is not")
        defaults.set("🔒🔒", forKey: "text")
        expect(defaults.string("text", atMost: 4) == "🔒🔒" && defaults.string("text", atMost: 3) == nil, "measured the same way")
        expect(defaults.string("nothing", atMost: 4) == nil, "nothing saved is nothing read")
        defaults.set(Data("12345".utf8), forKey: "number")
        let exact: Int? = defaults.saved("number", atMost: 5), short: Int? = defaults.saved("number", atMost: 4)
        expect(exact == 12345 && short == nil, "and what is saved another way is read only if it is no longer than Doc Lock saves")
        let nothing: Int? = defaults.saved("nothing", atMost: 5), unreadable: [Int]? = defaults.saved("number", atMost: 5)
        expect(nothing == nil && unreadable == nil, "nor if there is nothing, or it cannot be read")

        // The same measure for an app's identifier and name.
        let halfID = String(repeating: "🔒", count: 127)
        expect(ExcludedApp.sound([ExcludedApp(id: halfID + "a", name: "Fits"), ExcludedApp(id: halfID + "🔒", name: "Does not")])
                == [ExcludedApp(id: halfID + "a", name: "Fits")], "an identifier is measured in those units too")
        expect(ExcludedApp.sound([ExcludedApp(id: "a", name: String(repeating: "🔒", count: 60))])
                == [ExcludedApp(id: "a", name: String(repeating: "🔒", count: 50))], "and so is a name")

        // As long a list as Doc Lock could save is read, and no longer one.
        expect(ExcludedApp.longestSaved == 524_288, "how many bytes of a list of apps are read at most")
        let worst = ExcludedApp(id: String(repeating: "\u{1}", count: 255), name: String(repeating: "\u{1}", count: 100))
        let fullest = (1...200).map { ExcludedApp(id: String(worst.id.dropLast(3)) + String(format: "%03d", $0), name: worst.name) }
        let preferences = Preferences(defaults: defaults)
        preferences.snapExclusions = fullest
        let written = defaults.data(forKey: "snapExclusions") ?? Data()
        expect(preferences.snapExclusions == fullest && written.count > 400_000 && written.count <= ExcludedApp.longestSaved,
               "the longest list Doc Lock saves is within that: \(written.count)")
        let padded = written + Data(repeating: 0x20, count: ExcludedApp.longestSaved - written.count)
        defaults.set(padded, forKey: "snapExclusions")
        expect(preferences.snapExclusions == fullest, "a list of just that many bytes is read")
        defaults.set(padded + Data([0x20]), forKey: "snapExclusions")
        expect(preferences.snapExclusions.isEmpty, "one of a byte more was written by something else, and is not")
    }

    // MARK: What is kept

    do {
        let defaults = scratchDefaults()
        let preferences = Preferences(defaults: defaults)
        expect(preferences.zoneSpacing == .none, "to begin with there is no space around zones")
        expect(preferences.restoresSize && preferences.putsWindowsBack, "windows get their size back and are put back")
        expect(!preferences.pointerDisplayOnly && !preferences.otherButtonToggles, "zones are drawn on every display, by the key alone")
        expect(preferences.snapExclusions.isEmpty, "no app is left alone")
        expect(preferences.updateFrequency == .daily && preferences.lastUpdateCheck == nil && preferences.availableVersion == nil,
               "and Doc Lock looks for a newer version daily, having never looked yet")
        expect(preferences.lastUpdateFailure == nil && preferences.updateFailures == 0, "nor has a look ever failed")

        preferences.zoneSpacing = ZoneSpacing(gap: 8, margin: 24)
        preferences.restoresSize = false
        preferences.putsWindowsBack = false
        preferences.pointerDisplayOnly = true
        preferences.otherButtonToggles = true
        preferences.snapExclusions = [editor, browser]
        preferences.updateFrequency = .weekly
        let checked = Date(timeIntervalSinceReferenceDate: 800_000_000)
        preferences.lastUpdateCheck = checked
        preferences.availableVersion = "2.1"
        preferences.lastUpdateFailure = checked.addingTimeInterval(60)
        preferences.updateFailures = 3
        let again = Preferences(defaults: defaults)
        expect(again.zoneSpacing == ZoneSpacing(gap: 8, margin: 24), "the space around zones is kept")
        expect(!again.restoresSize && !again.putsWindowsBack && again.pointerDisplayOnly && again.otherButtonToggles, "as is how snapping behaves")
        expect(again.snapExclusions == [editor, browser], "which apps are left alone")
        expect(again.updateFrequency == .weekly && again.lastUpdateCheck == checked && again.availableVersion == "2.1",
               "how often to look for newer versions, and what is known of them")
        expect(again.lastUpdateFailure == checked.addingTimeInterval(60) && again.updateFailures == 3, "with the looks that failed")

        // One at a time, each in its own place.
        preferences.zoneSpacing.gap = 4
        expect(again.zoneSpacing == ZoneSpacing(gap: 4, margin: 24), "the gap can be changed alone")
        preferences.zoneSpacing.margin = 0
        expect(again.zoneSpacing == ZoneSpacing(gap: 4, margin: 0), "and so can the margin")
        preferences.restoresSize = true
        expect(again.restoresSize && !again.putsWindowsBack, "giving sizes back is one setting")
        preferences.putsWindowsBack = true
        preferences.restoresSize = false
        expect(!again.restoresSize && again.putsWindowsBack, "putting windows back another")
        preferences.pointerDisplayOnly = false
        expect(!again.pointerDisplayOnly && again.otherButtonToggles, "where zones are drawn is one")
        preferences.pointerDisplayOnly = true
        preferences.otherButtonToggles = false
        expect(again.pointerDisplayOnly && !again.otherButtonToggles, "the other mouse button another")
        preferences.lastUpdateCheck = nil
        preferences.availableVersion = nil
        expect(again.lastUpdateCheck == nil && again.availableVersion == nil && again.updateFrequency == .weekly,
               "what is known of versions can be forgotten")
        expect(again.lastUpdateFailure != nil && again.updateFailures == 3, "each thing by itself")
        preferences.lastUpdateFailure = nil
        preferences.updateFailures = 0
        expect(again.lastUpdateFailure == nil && again.updateFailures == 0, "and so can the failures")

        // Choosing an app twice lets it go again.
        preferences.snapExclusions = []
        preferences.toggleExclusion(editor)
        preferences.toggleExclusion(browser)
        expect(again.snapExclusions == [editor, browser], "choosing an app leaves its windows alone")
        preferences.toggleExclusion(ExcludedApp(id: editor.id, name: "Editor under another name"))
        expect(again.snapExclusions == [browser], "choosing it again, whatever it is called now, lets them snap")
        preferences.toggleExclusion(browser)
        expect(again.snapExclusions.isEmpty, "down to none")
    }
    do {
        // The defaults may have been written by something else.
        let defaults = scratchDefaults()
        let preferences = Preferences(defaults: defaults)
        defaults.set("a lot", forKey: "zoneGap")
        defaults.set(-5, forKey: "zoneMargin")
        expect(preferences.zoneSpacing == .none, "space that is not a number, or less than none, is none")
        defaults.set(7.6, forKey: "zoneGap")
        defaults.set(1000, forKey: "zoneMargin")
        expect(preferences.zoneSpacing == ZoneSpacing(gap: 8, margin: 32), "and any other is brought to a whole number within the limit")

        // How often to look for a newer version.
        for frequency in UpdateFrequency.allCases {
            preferences.updateFrequency = frequency
            expect(preferences.updateFrequency == frequency && defaults.string(forKey: "updateFrequency") == frequency.rawValue,
                   "each choice is kept under its name: \(frequency)")
        }
        defaults.set("hourly", forKey: "updateFrequency")
        expect(preferences.updateFrequency == .daily, "something that is none of the choices is no choice, and Doc Lock looks as often as with none")
        defaults.set(7, forKey: "updateFrequency")
        expect(preferences.updateFrequency == .daily, "whatever kind of thing it is")
        // Before there was a choice of how often there was a switch.
        defaults.set(false, forKey: "checksForUpdates")
        expect(preferences.updateFrequency == .never, "a copy on which looking by itself was switched off, with no choice made since, does not look")
        defaults.removeObject(forKey: "updateFrequency")
        expect(preferences.updateFrequency == .never, "nor does it where no choice was ever kept")
        defaults.set(true, forKey: "checksForUpdates")
        expect(preferences.updateFrequency == .daily, "one that was switched on looks daily")
        defaults.removeObject(forKey: "checksForUpdates")
        expect(preferences.updateFrequency == .daily, "and so does one on which the switch was never touched")
        defaults.set(false, forKey: "checksForUpdates")
        preferences.updateFrequency = .weekly
        expect(preferences.updateFrequency == .weekly, "a choice made since counts, and the switch no longer does")
        preferences.updateFrequency = .monthly
        expect(preferences.updateFrequency == .monthly && defaults.object(forKey: "checksForUpdates") != nil && !defaults.bool(forKey: "checksForUpdates"),
               "whichever it is, with the switch left as it was")
        defaults.set(true, forKey: "checksForUpdates")
        preferences.updateFrequency = .never
        expect(preferences.updateFrequency == .never, "and never is never, though the switch was on")
        defaults.set(Data("not a list".utf8), forKey: "snapExclusions")
        expect(preferences.snapExclusions.isEmpty, "a list of apps that cannot be read is no list")
        defaults.set("com.example.editor", forKey: "snapExclusions")
        expect(preferences.snapExclusions.isEmpty, "whatever kind of thing it is")
        let saved = try? JSONEncoder().encode([editor, editor, ExcludedApp(id: "", name: "x")])
        defaults.set(saved, forKey: "snapExclusions")
        expect(preferences.snapExclusions == [editor], "and one that can is tidied as it is read")
        preferences.snapExclusions = [browser, browser]
        expect(defaults.data(forKey: "snapExclusions").flatMap { try? JSONDecoder().decode([ExcludedApp].self, from: $0) } == [browser],
               "and as it is written")
        defaults.set("yesterday", forKey: "lastUpdateCheck")
        defaults.set(21, forKey: "availableVersion")
        expect(preferences.lastUpdateCheck == nil, "a time that is not a time is no time")
        defaults.set("an hour ago", forKey: "lastUpdateFailure")
        expect(preferences.lastUpdateFailure == nil, "whichever time it is")
        for (written, read) in [(-3, 0), (0, 0), (16, 16), (17, 16), (1_000_000, 16)] {
            defaults.set(written, forKey: "updateFailures")
            expect(preferences.updateFailures == read, "\(written) failures written are read as \(read)")
        }
        for written in ["many", Date(), 1e308, -1e308, Double.nan, [3]] as [Any] {
            defaults.set(written, forKey: "updateFailures")
            expect((0...16).contains(preferences.updateFailures), "and \(written) as some number that could have been counted")
        }
        expect(preferences.availableVersion == "21", "and a version is whatever was written, to be read with care")
        expect(Version.longest == 24 && Version("v99999.99999.99999.99999") != nil && "v99999.99999.99999.99999".count == 24,
               "the longest a version can be")
        defaults.set("v99999.99999.99999.99999", forKey: "availableVersion")
        expect(preferences.availableVersion == "v99999.99999.99999.99999", "as long a version as there can be is read")
        defaults.set("v99999.99999.99999.99999.", forKey: "availableVersion")
        expect(preferences.availableVersion == nil, "anything longer is no version, and is not")
    }
}

// MARK: - Something on its way

func runTransferTests() {
    let elsewhere = URL(string: "https://files.example.com/DocLock-2.0.dmg")
    func bytes(_ count: Int) -> Data { Data(repeating: 7, count: count) }

    // Where it goes.
    do {
        var question = Transfer(limit: 10)
        expect(!question.follows(to: elsewhere) && question.hops == 0, "unless it is said where it may go, it is followed nowhere")

        var asked: [URL] = []
        var file = Transfer(limit: 10) { asked.append($0); return $0.host == "files.example.com" }
        expect(!file.follows(to: URL(string: "https://evil.example.com/DocLock-2.0.dmg")) && file.hops == 0,
               "a file is not followed where it may not go, and that is not counted")
        expect(!file.follows(to: nil) && file.hops == 0 && asked.count == 1, "nor to nowhere that can be read, which nobody is asked about")
        expect(Transfer.mostHops == 3, "it is sent on three times at most")
        for hop in 1...Transfer.mostHops {
            expect(file.follows(to: elsewhere) && file.hops == hop, "it goes where it may, and that is counted: \(hop)")
        }
        expect(!file.follows(to: elsewhere) && file.hops == Transfer.mostHops, "and no further once it has been sent on that often")
        expect(asked.count == 1 + Transfer.mostHops, "after which nobody is asked whether it may")
    }

    // What answer is read.
    do {
        var transfer = Transfer(limit: 10)
        expect(!transfer.isRead, "until an answer has begun, none is read")
        expect(transfer.wants(status: 200, length: 10) && transfer.isRead, "a plain success of no more than is taken is read")
        expect(transfer.wants(status: 200, length: 0) && transfer.isRead, "down to one of nothing at all")
        expect(transfer.wants(status: 200, length: -1) && transfer.isRead, "and so is one that does not say how long it is")
        expect(!transfer.wants(status: 200, length: 11) && !transfer.isRead, "one said to be longer is not")
        for status in [nil, 0, 199, 201, 204, 206, 301, 302, 304, 403, 404, 500] as [Int?] {
            expect(!transfer.wants(status: status, length: 5) && !transfer.isRead, "nor is anything but a plain success: \(String(describing: status))")
        }
        expect(!transfer.wants(status: 404, length: 11) && !transfer.isRead, "least of all one that is both")
        expect(transfer.wants(status: 200, length: 5) && transfer.isRead, "the answer that came last is the one that counts")
        var none = Transfer(limit: 0)
        expect(!none.wants(status: 200, length: 1) && none.wants(status: 200, length: 0), "the most that is taken is the transfer's own")
    }

    // What comes of it.
    do {
        var transfer = Transfer(limit: 10)
        expect(transfer.data.isEmpty && transfer.result(failed: false) == nil, "nothing has come to begin with, and nothing is handed over")
        expect(!transfer.take(bytes(2)) && transfer.data.isEmpty && transfer.result(failed: false) == nil,
               "nothing is taken before an answer that is read has begun")
        expect(!transfer.wants(status: 302, length: 2) && !transfer.take(bytes(2)) && transfer.data.isEmpty
            && transfer.result(failed: false) == nil, "nor of an answer that is not read")
        expect(transfer.wants(status: 200, length: 10) && transfer.result(failed: false) == Data(), "one that is, has nothing in it yet")
        expect(transfer.take(bytes(4)) && transfer.take(Data([1, 2, 3])) && transfer.data == bytes(4) + Data([1, 2, 3]),
               "what comes is added to what came before, in order")
        expect(transfer.take(bytes(3)) && transfer.data.count == 10, "up to as much as is taken")
        expect(transfer.result(failed: false) == bytes(4) + Data([1, 2, 3]) + bytes(3), "and is handed over whole")
        expect(transfer.result(failed: true) == nil, "unless it did not all come")
        expect(!transfer.take(bytes(1)), "one byte more than is taken is not worth waiting for the rest")
        expect(transfer.result(failed: false) == nil && transfer.result(failed: true) == nil, "and none of it is handed over then")
        var long = Transfer(limit: 3)
        expect(long.wants(status: 200, length: -1) && !long.take(bytes(4)) && long.result(failed: false) == nil,
               "nor of one that is too long from the first")
        var none = Transfer(limit: 0)
        expect(none.wants(status: 200, length: 0) && none.take(Data()) && none.result(failed: false) == Data()
            && none.result(failed: true) == nil, "an answer with nothing in it is an answer, if it came")
        var turned = Transfer(limit: 10)
        expect(turned.wants(status: 200, length: 4) && turned.take(bytes(4)) && !turned.wants(status: 500, length: 4)
            && turned.result(failed: false) == nil, "what came of an answer is not handed over once another has begun that is not read")
    }
}
