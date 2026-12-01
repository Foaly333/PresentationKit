//
//  PreviewColumnView.swift
//  PresentationUIKit
//
//  Nebenspalte des Modus „Vorschau“: die naechste Folie (Basisbild,
//  Bild-Elemente und gespeicherte Annotationen, nicht beschreibbar; Tipp
//  blaettert weiter), darunter Uhrzeit und Arbeitsphasen-Timer. Reine
//  Operator-Ansicht auf dem Geraet; der Beamer zeigt weiter nur die Folie.
//

import SwiftUI

struct PreviewColumnView: View {

    let viewModel: PresentationViewModel
    /// true: Spalte liegt unter der Folie (Hochformat) — Inhalte nebeneinander.
    let isBelowSlide: Bool

    var body: some View {
        let layout = isBelowSlide
            ? AnyLayout(HStackLayout(alignment: .top, spacing: 20))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: 20))
        layout {
            NextSlidePreviewView(viewModel: viewModel)
            VStack(alignment: .leading, spacing: 16) {
                clock
                timer
            }
            .frame(maxWidth: isBelowSlide ? 260 : .infinity, alignment: .leading)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(.white)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("praesentation.vorschau")
    }

    private var clock: some View {
        VStack(alignment: .leading, spacing: 4) {
            ColumnHeading(text: localized("Uhrzeit"))
            TimelineView(.everyMinute) { context in
                Text(AgendaPopoverView.wallClock(context.date))
                    .font(.system(size: 44, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("praesentation.vorschau.uhr")
    }

    private var timer: some View {
        VStack(alignment: .leading, spacing: 6) {
            ColumnHeading(text: localized("Arbeitsphase"))
            if viewModel.sessionTimer.isActive {
                SessionTimerOverlay(timer: viewModel.sessionTimer, fontSize: 40, hidesAfterExpiry: false)
            } else {
                Text(localized("Kein Timer aktiv."))
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("praesentation.vorschau.timer")
    }
}

/// Kleine Ueberschrift eines Abschnitts der Nebenspalte.
struct ColumnHeading: View {
    let text: String

    var body: some View {
        Text(text.uppercased())
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white.opacity(0.6))
    }
}

/// Vorschau der Folgeseite. Laedt das Rendering bei jeder moeglichen
/// Aenderung der Folgeseite neu; bis dahin steht die Kachel bzw. ein Platzhalter.
private struct NextSlidePreviewView: View {

    let viewModel: PresentationViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ColumnHeading(text: localized("Nächste Folie"))
            if let next = viewModel.nextPage {
                Button {
                    viewModel.showNextPage()
                } label: {
                    slideImage(for: next.id)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("praesentation.vorschau.naechsteFolie")
                .accessibilityLabel(Text(localized("Nächste Folie, Seite \(viewModel.currentIndex + 2)")))
                .accessibilityHint(Text(localized("Blättert weiter.")))
            } else {
                endOfPresentation
            }
        }
        .task(id: viewModel.nextPagePreviewRevision) {
            await viewModel.loadNextPagePreview()
        }
    }

    @ViewBuilder
    private func slideImage(for pageID: UUID) -> some View {
        let image = viewModel.nextPagePreviewImage ?? viewModel.thumbnails[pageID]
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(image.size, contentMode: .fit)
            } else {
                Color.white
                    .aspectRatio(4.0 / 3.0, contentMode: .fit)
                    .overlay { ProgressView().controlSize(.small) }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(.white.opacity(0.3), lineWidth: 1)
        }
        .contentShape(Rectangle())
    }

    private var endOfPresentation: some View {
        RoundedRectangle(cornerRadius: 8)
            .strokeBorder(.white.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [6, 4]))
            .aspectRatio(4.0 / 3.0, contentMode: .fit)
            .overlay {
                Text(localized("Ende der Präsentation"))
                    .font(.headline)
                    .foregroundStyle(.white.opacity(0.75))
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("praesentation.vorschau.ende")
    }
}
