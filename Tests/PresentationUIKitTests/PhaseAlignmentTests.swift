//
//  PhaseAlignmentTests.swift
//  PresentationUIKitTests
//
//  Abgleich gezeigte Phase ↔ Soll-Phase und Suche der naechsten Phase in der
//  Agenda (reine Funktionen der Regie-Spalte).
//

import Foundation
import Testing
@testable import PresentationCoreKit
@testable import PresentationUIKit

@Suite("PhaseAlignment")
struct PhaseAlignmentTests {

    private let items: [AgendaItem] = ["Einstieg", "Erarbeitung", "Sicherung"].map {
        AgendaItem(id: UUID(), title: $0, detail: nil, form: nil, durationMinutes: 15, materialTitles: [])
    }

    // MARK: - Soll-Phase

    @Test("Soll-Phase je Zustand", arguments: [
        (AgendaState.item(index: 1, remainingMinutes: 4), 1 as Int?),
        (AgendaState.pause(nextIndex: 2), 2),
        (AgendaState.pause(nextIndex: nil), 2),
        (AgendaState.overrun(minutes: 3), 2),
        (AgendaState.afterSession, 2),
        (AgendaState.beforeSession(minutesUntilStart: 5), nil),
    ])
    func targetIndex_perState(state: AgendaState, expected: Int?) {
        #expect(PhaseAlignment.targetIndex(for: state, itemCount: 3) == expected)
    }

    @Test("Ohne Agenda-Punkte gibt es keine Soll-Phase")
    func targetIndex_emptyAgenda() {
        #expect(PhaseAlignment.targetIndex(for: .item(index: 0, remainingMinutes: 1), itemCount: 0) == nil)
    }

    // MARK: - Abgleich

    @Test("Gezeigte Phase vor, auf und hinter der Soll-Phase", arguments: [
        (0, ScheduleDeviation.behind(phases: 2)),
        (1, ScheduleDeviation.behind(phases: 1)),
        (2, ScheduleDeviation.onSchedule),
    ])
    func deviation_comparesIndices(shown: Int, expected: ScheduleDeviation) {
        let deviation = PhaseAlignment.deviation(
            shownIndex: shown, state: .item(index: 2, remainingMinutes: 5), itemCount: 3
        )
        #expect(deviation == expected)
    }

    @Test("Weiter als geplant ergibt „vor Soll“")
    func deviation_ahead() {
        let deviation = PhaseAlignment.deviation(
            shownIndex: 2, state: .item(index: 0, remainingMinutes: 5), itemCount: 3
        )
        #expect(deviation == .ahead(phases: 2))
    }

    @Test("Ohne gezeigte Phase oder vor Sitzungsbeginn kein Hinweis")
    func deviation_missingSides() {
        #expect(PhaseAlignment.deviation(shownIndex: nil, state: .item(index: 0, remainingMinutes: 1), itemCount: 3) == nil)
        #expect(PhaseAlignment.deviation(shownIndex: 1, state: .beforeSession(minutesUntilStart: 3), itemCount: 3) == nil)
    }

    // MARK: - Naechste Phase

    @Test("Naechste Phase ist der folgende Agenda-Punkt")
    func nextAgendaItem_followingItem() {
        #expect(PhaseAlignment.nextAgendaItem(after: items[0].id, in: items) == .item(items[1]))
    }

    @Test("Auf der letzten Phase ist die Agenda zu Ende")
    func nextAgendaItem_lastItem() {
        #expect(PhaseAlignment.nextAgendaItem(after: items[2].id, in: items) == .endOfAgenda)
    }

    @Test("Vor der ersten Phase ist die erste die naechste")
    func nextAgendaItem_beforeFirstPhase() {
        #expect(PhaseAlignment.nextAgendaItem(after: nil, in: items) == .item(items[0]))
    }

    @Test("Unbekannte Phase oder leere Agenda erlauben keine Aussage")
    func nextAgendaItem_unknown() {
        #expect(PhaseAlignment.nextAgendaItem(after: UUID(), in: items) == .unknown)
        #expect(PhaseAlignment.nextAgendaItem(after: items[0].id, in: []) == .unknown)
    }
}
