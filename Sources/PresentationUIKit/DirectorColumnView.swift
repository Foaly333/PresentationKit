//
//  DirectorColumnView.swift
//  PresentationUIKit
//
//  Nebenspalte des Modus „Regie“: oben die Phase der aktuellen Folie (Titel,
//  Form, Beschreibung, Materialtitel), darunter der Soll-Stand laut Agenda,
//  darunter die naechste Phase. Ohne Agenda-Eingabe entfaellt der Soll-Teil,
//  ohne Seitenkontext steht ein Hinweis. Reine Operator-Ansicht; der Beamer
//  zeigt weiter nur die Folie. Alle Ableitungen liefert das ViewModel.
//

import PresentationCoreKit
import SwiftUI

struct DirectorColumnView: View {

    let viewModel: PresentationViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                currentPhaseSection
                if viewModel.hasAgenda {
                    DirectorScheduleSection(viewModel: viewModel)
                }
                nextPhaseSection
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(.white)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("praesentation.regie")
    }

    private var currentPhaseSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            ColumnHeading(text: localized("Aktuelle Phase"))
            if let phase = viewModel.currentPhase {
                PhaseCardView(phase: phase, isProminent: true)
            } else {
                Text(localized("Keine Phase hinterlegt."))
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("praesentation.regie.phase")
    }

    private var nextPhaseSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            ColumnHeading(text: localized("Nächste Phase"))
            if let phase = viewModel.nextPhase {
                PhaseCardView(phase: phase, isProminent: false)
            } else {
                Text(localized("Keine weitere Phase."))
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("praesentation.regie.naechstePhase")
    }
}

/// Titel, Form, Dauer, Beschreibung und Materialtitel einer Phase. Titel und
/// Beschreibung koennen rohes HTML tragen (wie in `PageContextOverlay`).
struct PhaseCardView: View {

    let phase: PhaseSummary
    /// Aktuelle Phase: groesserer Titel, volle Beschreibung.
    let isProminent: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(phase.title.strippingHTMLTags)
                    .font(isProminent ? .title3.weight(.semibold) : .headline)
                if let form = phase.form, !form.isEmpty {
                    Text(form)
                        .font(.caption)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.white.opacity(0.2), in: Capsule())
                }
                if let minutes = phase.durationMinutes, minutes > 0 {
                    Text(localized("(\(minutes) min)"))
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                }
            }

            if let detail = phase.detail?.strippingHTMLTags, !detail.isEmpty {
                Text(detail)
                    .font(isProminent ? .subheadline : .caption)
                    .foregroundStyle(.white.opacity(isProminent ? 0.9 : 0.7))
                    .lineLimit(isProminent ? nil : 3)
            } else if isProminent {
                Text(localized("Keine Beschreibung hinterlegt."))
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.6))
            }

            // Index als ID — Materialtitel duerfen doppelt vorkommen.
            ForEach(Array(phase.materialTitles.enumerated()), id: \.offset) { _, title in
                Label(title.strippingHTMLTags, systemImage: "doc.text")
                    .font(.caption)
                    .labelStyle(.titleAndIcon)
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
