//
//  DirectorScheduleSection.swift
//  PresentationUIKit
//
//  Soll-Stand der Regie-Spalte: Soll-Phase mit Restminuten und
//  Uhrzeit-Fenster (bzw. Pause, Ueberzug, vor/nach der Sitzung) und ein
//  Hinweis, wenn die gezeigte Phase vor oder hinter der Soll-Phase liegt.
//  Dieselbe Rechnung wie Soll-Chip und Agenda-Popover; der 10-Sekunden-Takt
//  haelt die Minutenangaben aktuell.
//

import PresentationCoreKit
import SwiftUI

struct DirectorScheduleSection: View {

    let viewModel: PresentationViewModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: 10)) { context in
            if let status = viewModel.agendaStatus(now: context.date) {
                VStack(alignment: .leading, spacing: 8) {
                    ColumnHeading(text: localized("Soll laut Plan"))
                    stateView(status: status)
                    if let deviation = viewModel.scheduleDeviation(for: status) {
                        deviationBadge(deviation)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("praesentation.regie.soll")
    }

    // MARK: - Zustand

    @ViewBuilder
    private func stateView(status: AgendaStatus) -> some View {
        switch status.state {
        case .item(let index, let remaining):
            if status.windows.indices.contains(index) {
                let window = status.windows[index]
                VStack(alignment: .leading, spacing: 4) {
                    Text(window.item.title.strippingHTMLTags)
                        .font(.headline)
                    HStack(spacing: 12) {
                        Text(localized("noch \(remaining) min"))
                            .font(.title3.weight(.semibold).monospacedDigit())
                        Text("\(AgendaPopoverView.wallClock(window.start))–\(AgendaPopoverView.wallClock(window.end))")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
            }
        case .beforeSession(let minutes):
            stateText(localized("Beginn in \(minutes) min"))
        case .pause(let next):
            if let next, status.windows.indices.contains(next) {
                stateText(localized("Pause · dann \(status.windows[next].item.title.strippingHTMLTags)"))
            } else {
                stateText(localized("Pause"))
            }
        case .overrun(let minutes):
            stateText(localized("Plan +\(minutes) min"), color: .orange)
        case .afterSession:
            stateText(localized("Sitzung beendet"))
        }
    }

    private func stateText(_ text: String, color: Color = .white) -> some View {
        Text(text)
            .font(.headline)
            .foregroundStyle(color)
    }

    // MARK: - Abgleich gezeigte ↔ Soll-Phase

    private func deviationBadge(_ deviation: ScheduleDeviation) -> some View {
        let (text, symbol, color) = Self.presentation(of: deviation)
        return Label(text, systemImage: symbol)
            .font(.subheadline.weight(.semibold))
            .labelStyle(.titleAndIcon)
            .foregroundStyle(color)
            .accessibilityIdentifier("praesentation.regie.abgleich")
    }

    /// Text, Symbol und Farbe des Abgleich-Hinweises.
    private static func presentation(of deviation: ScheduleDeviation) -> (String, String, Color) {
        switch deviation {
        case .onSchedule:
            return (localized("Im Soll"), "checkmark.circle", .green)
        case .behind(let phases):
            let text = phases == 1
                ? localized("1 Phase hinter Soll")
                : localized("\(phases) Phasen hinter Soll")
            return (text, "tortoise", .orange)
        case .ahead(let phases):
            let text = phases == 1
                ? localized("1 Phase vor Soll")
                : localized("\(phases) Phasen vor Soll")
            return (text, "hare", .cyan)
        }
    }
}
