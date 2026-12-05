import Foundation
import Testing
@testable import KeptCore

@Suite struct FSRSTests {
    private let fsrs = FSRS(desiredRetention: 0.9)
    private let start = date("2026-12-05T09:00:00.000Z")
    private let minute: TimeInterval = 60
    private let day: TimeInterval = 86400

    private func review(_ id: String, _ grade: Grade, at time: Date, on dev: String = "mac") -> LoggedEvent {
        LoggedEvent(device: device(dev), event: ProgressEvent(at: time, card: card(id), kind: .review(grade)))
    }

    @Test func reviewLineRoundTrips() {
        let event = ProgressEvent(at: start, card: card("a"), kind: .review(.good))
        let line = ProgressLog.line(for: event)
        #expect(String(decoding: line, as: UTF8.self) == #"{"at":"2026-12-05T09:00:00.000Z","card":"a","type":"review","grade":3}"# + "\n")
        #expect(ProgressLog.parse(line) == [event])
    }

    @Test func skipsReviewWithoutAValidGrade() {
        let text = """
        {"at":"2026-12-05T09:00:00.000Z","card":"a","type":"review"}
        {"at":"2026-12-05T09:00:00.000Z","card":"b","type":"review","grade":5}
        {"at":"2026-12-05T09:00:00.000Z","card":"c","type":"review","grade":"3"}
        {"at":"2026-12-05T09:00:00.000Z","card":"d","type":"review","grade":1}
        """
        #expect(ProgressLog.parse(Data(text.utf8)).map(\.kind) == [.review(.again)])
    }

    @Test func firstGoodGoesToTheSecondLearningStep() throws {
        let schedule = try #require(fsrs.schedules(in: [review("a", .good, at: start)])[card("a")])
        #expect(schedule.phase == .learning(step: 1))
        #expect(schedule.due == start + 10 * minute)
        #expect(abs(schedule.stability - 2.3065) < 1e-9)
        // w4 - e^(2 * w5) + 1
        #expect(abs(schedule.difficulty - 2.11810) < 1e-4)
        #expect(schedule.level == .learning)
    }

    @Test func hardOnTheFirstStepWaitsBetweenTheTwoSteps() throws {
        let schedule = try #require(fsrs.schedules(in: [review("a", .hard, at: start)])[card("a")])
        #expect(schedule.phase == .learning(step: 0))
        #expect(schedule.due == start + 5.5 * minute)
    }

    @Test func secondGoodGraduatesWithTheFirstStability() throws {
        let events = [review("a", .good, at: start), review("a", .good, at: start + 10 * minute)]
        let schedule = try #require(fsrs.schedules(in: events)[card("a")])
        #expect(schedule.phase == .review)
        // Same-day Good keeps stability at least the same; 2.3065 rounds to 2 days, too short for fuzz.
        #expect(abs(schedule.stability - 2.3065) < 1e-9)
        #expect(schedule.due == start + 10 * minute + 2 * day)
        #expect(schedule.level == .familiar)
    }

    @Test func easyGraduatesAtOnceWithFuzz() throws {
        let schedule = try #require(fsrs.schedules(in: [review("a", .easy, at: start)])[card("a")])
        #expect(schedule.phase == .review)
        // Stability 8.2956 is 8 days; the fuzz range for 8 days is 6...10.
        let days = schedule.due.timeIntervalSince(start) / day
        #expect((6...10).contains(Int(days)) && days == days.rounded())
    }

    @Test func againInReviewGoesToRelearning() throws {
        let events = [review("a", .easy, at: start), review("a", .again, at: start + 30 * day)]
        let schedule = try #require(fsrs.schedules(in: events)[card("a")])
        #expect(schedule.phase == .relearning(step: 0))
        #expect(schedule.due == start + 30 * day + 10 * minute)
        #expect(schedule.stability < 8.2956)
        #expect(schedule.level == .learning)
    }

    @Test func intervalAtNinetyPercentIsTheStability() {
        #expect(fsrs.intervalDays(2, fuzz: 0) == 2)
        #expect(FSRS(desiredRetention: 0.95).intervalDays(2.3065, fuzz: 0) == 1)
        // 100 days: fuzz delta 1 + 0.675 + 1.3 + 4 = 6.975, so 93...107.
        #expect(fsrs.intervalDays(100, fuzz: 0) == 93)
        #expect(fsrs.intervalDays(100, fuzz: 0.999_999) == 107)
    }

    @Test func masteredFromTwentyOneDays() {
        let schedule = CardSchedule(phase: .review, stability: 21, difficulty: 5, lastReview: start, due: start)
        #expect(schedule.level == .mastered)
        var almost = schedule
        almost.stability = 20.9
        #expect(almost.level == .familiar)
    }

    @Test func everyDeviceGetsTheSameSchedules() {
        let mac = [ProgressEvent(at: start, card: card("a"), kind: .review(.easy)),
                   ProgressEvent(at: start + 9 * day, card: card("a"), kind: .review(.good))]
        let phone = [ProgressEvent(at: start + 3 * day, card: card("b"), kind: .review(.easy))]
        let one = fsrs.schedules(in: ProgressLog.merge([device("mac"): mac, device("phone"): phone]))
        let other = fsrs.schedules(in: ProgressLog.merge([device("phone"): phone, device("mac"): mac]))
        #expect(one == other)
        #expect(one.count == 2)
    }

    @Test func fuzzDependsOnlyOnCardAndTime() {
        let a = FSRS.unitRandom(card: card("a"), at: start)
        #expect(a == FSRS.unitRandom(card: card("a"), at: start))
        #expect(a != FSRS.unitRandom(card: card("b"), at: start))
        #expect((0..<1).contains(a))
    }

    @Test func unreviewedCardsHaveNoSchedule() {
        let events = [LoggedEvent(device: device("mac"), event: ProgressEvent(at: start, card: card("a"), kind: .aside))]
        #expect(fsrs.schedules(in: events).isEmpty)
    }
}
