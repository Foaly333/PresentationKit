//
//  PhaseAlignment.swift
//  PresentationUIKit
//
//  Ableitungen fuer die Regie-Spalte: Zusammenfassung einer Phase aus
//  Seitenkontext bzw. Agenda-Punkt, naechste Phase der Agenda und der Abgleich
//  der gezeigten Phase mit der Soll-Phase. Reine Funktionen auf Werten — die
//  Zuordnung laeuft ueber die gemeinsame ID von `PageContext` und `AgendaItem`
//  (beide tragen die ID des Agenda-Abschnitts, aus dem die App sie baut).
//

import Foundation
import PresentationCoreKit

/// Anzeigewert einer Phase in der Regie-Spalte.
nonisolated struct PhaseSummary: Equatable, Sendable {
    let id: UUID
    let title: String
    let detail: String?
    let form: String?
    /// Geplante Dauer; nil, wenn die Phase nur aus dem Seitenkontext stammt.
    let durationMinutes: Int?
    let materialTitles: [String]

    /// Phase aus dem Seitenkontext, ergaenzt um Dauer und Materialtitel des
    /// passenden Agenda-Punkts (falls vorhanden).
    init(context: PageContext, item: AgendaItem?) {
        id = context.id
        title = context.title
        detail = context.detail
        form = context.form
        durationMinutes = item?.durationMinutes
        materialTitles = item?.materialTitles ?? []
    }

    init(item: AgendaItem) {
        id = item.id
        title = item.title
        detail = item.detail
        form = item.form
        durationMinutes = item.durationMinutes
        materialTitles = item.materialTitles
    }
}

/// Lage der gezeigten Phase gegenueber der Soll-Phase, in Agenda-Punkten.
nonisolated enum ScheduleDeviation: Equatable, Sendable {
    case onSchedule
    /// Die gezeigte Phase liegt so viele Punkte vor der Soll-Phase.
    case behind(phases: Int)
    /// Die gezeigte Phase liegt so viele Punkte hinter der Soll-Phase.
    case ahead(phases: Int)
}

nonisolated enum PhaseAlignment {

    /// Index des Agenda-Punkts mit der ID der Phase; nil ohne Treffer.
    static func agendaIndex(of phaseID: UUID?, in items: [AgendaItem]) -> Int? {
        guard let phaseID else { return nil }
        return items.firstIndex { $0.id == phaseID }
    }

    /// Index der Soll-Phase: der laufende Punkt, in der Pause der naechste;
    /// nach verbrauchtem Plan der letzte. Vor Sitzungsbeginn gibt es keine.
    static func targetIndex(for state: AgendaState, itemCount: Int) -> Int? {
        guard itemCount > 0 else { return nil }
        switch state {
        case .item(let index, _):
            return index
        case .pause(let next):
            return next ?? itemCount - 1
        case .overrun, .afterSession:
            return itemCount - 1
        case .beforeSession:
            return nil
        }
    }

    /// Abgleich gezeigte ↔ Soll-Phase; nil, wenn eine der beiden fehlt.
    static func deviation(shownIndex: Int?, state: AgendaState, itemCount: Int) -> ScheduleDeviation? {
        guard let shownIndex,
              let target = targetIndex(for: state, itemCount: itemCount) else { return nil }
        if shownIndex < target { return .behind(phases: target - shownIndex) }
        if shownIndex > target { return .ahead(phases: shownIndex - target) }
        return .onSchedule
    }

    /// Naechster Agenda-Punkt nach der gezeigten Phase. Ohne gezeigte Phase
    /// (Seiten vor dem ersten Kontext) der erste Punkt.
    static func nextAgendaItem(after phaseID: UUID?, in items: [AgendaItem]) -> NextAgendaItem {
        guard !items.isEmpty else { return .unknown }
        guard let phaseID else { return .item(items[0]) }
        guard let index = agendaIndex(of: phaseID, in: items) else { return .unknown }
        let next = index + 1
        return items.indices.contains(next) ? .item(items[next]) : .endOfAgenda
    }
}

/// Ergebnis der Suche nach der naechsten Phase in der Agenda.
nonisolated enum NextAgendaItem: Equatable, Sendable {
    case item(AgendaItem)
    /// Die gezeigte Phase ist der letzte Agenda-Punkt.
    case endOfAgenda
    /// Keine Aussage moeglich (keine Agenda, Phase nicht in der Agenda) — der
    /// Aufrufer faellt auf die Seitenfolge zurueck.
    case unknown
}
