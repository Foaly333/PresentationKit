//
//  CompanionColumnView.swift
//  PresentationUIKit
//
//  Nebenspalte des Modus „Begleitspalte“: eine Begleitseite der App (etwa die
//  Loesung zum gezeigten Blatt) gross und nicht beschreibbar. Sie blaettert
//  unabhaengig von der Praesentation — Schaltflaechen, Seitenanzeige und
//  Wischen wirken nur hier, die Folie und der Beamer bleiben stehen. Doppeltipp
//  und Pinch zoomen nur die Spalte; im Zoom verschiebt Ziehen den Ausschnitt.
//  Reine Operator-Ansicht; der Beamer zeigt nie Begleitseiten.
//

import SwiftUI

struct CompanionColumnView: View {

    let viewModel: PresentationViewModel

    var body: some View {
        VStack(spacing: 10) {
            header
            content
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(.white)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("praesentation.begleitspalte")
        .task(id: viewModel.companionImageKey) {
            await viewModel.loadCompanionImage()
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            ColumnHeading(text: viewModel.title(for: .companion))
            Spacer(minLength: 0)
            if let label = viewModel.companionPageLabel {
                Button {
                    viewModel.showPreviousCompanionPage()
                } label: {
                    Image(systemName: "chevron.left")
                }
                .disabled(!viewModel.companionBrowser.canGoBack)
                .accessibilityIdentifier("praesentation.begleitspalte.zurueck")
                .accessibilityLabel(Text(localized("Vorherige Begleitseite")))

                Text(label)
                    .font(.subheadline.monospacedDigit())
                    .accessibilityIdentifier("praesentation.begleitspalte.seitenanzeige")
                    .accessibilityLabel(Text(localized("Begleitseite \(viewModel.companionBrowser.index + 1) von \(viewModel.companionBrowser.pageCount)")))

                Button {
                    viewModel.showNextCompanionPage()
                } label: {
                    Image(systemName: "chevron.right")
                }
                .disabled(!viewModel.companionBrowser.canGoForward)
                .accessibilityIdentifier("praesentation.begleitspalte.weiter")
                .accessibilityLabel(Text(localized("Nächste Begleitseite")))
            }
        }
        .font(.title3)
        .buttonStyle(.borderless)
        .tint(.white)
    }

    @ViewBuilder
    private var content: some View {
        if let key = viewModel.companionImageKey {
            CompanionPageView(
                image: viewModel.currentCompanionImage,
                onSwipeLeft: { viewModel.showNextCompanionPage() },
                onSwipeRight: { viewModel.showPreviousCompanionPage() }
            )
            // Neue Seite → neuer Zoomzustand.
            .id(key)
            .accessibilityIdentifier("praesentation.begleitspalte.seite")
        } else {
            Text(viewModel.companionEmptyMessage)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.6))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier("praesentation.begleitspalte.hinweis")
        }
    }
}

/// Eine Begleitseite, aspect fit, mit eigenem Zoom (1–4) und Wischen zum
/// Blaettern, solange nicht gezoomt ist.
private struct CompanionPageView: View {

    let image: UIImage?
    let onSwipeLeft: () -> Void
    let onSwipeRight: () -> Void

    private static let maxScale: CGFloat = 4
    private static let doubleTapScale: CGFloat = 2
    private static let swipeThreshold: CGFloat = 60

    @State private var scale: CGFloat = 1
    @State private var pinchStartScale: CGFloat?
    @State private var offset: CGSize = .zero
    @State private var dragStartOffset: CGSize?

    var body: some View {
        GeometryReader { geometry in
            Group {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .background(Color.white)
                } else {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.white)
                }
            }
            .scaleEffect(scale)
            .offset(offset)
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                withAnimation(.easeInOut(duration: 0.2)) {
                    if scale > 1 {
                        scale = 1
                        offset = .zero
                    } else {
                        scale = Self.doubleTapScale
                    }
                }
            }
            .gesture(magnify(in: geometry.size))
            .simultaneousGesture(drag(in: geometry.size))
        }
    }

    private func magnify(in size: CGSize) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let start = pinchStartScale ?? scale
                pinchStartScale = start
                scale = min(max(start * value.magnification, 1), Self.maxScale)
                offset = clampedOffset(offset, in: size)
            }
            .onEnded { _ in
                pinchStartScale = nil
                if scale <= 1.01 {
                    withAnimation(.easeOut(duration: 0.15)) {
                        scale = 1
                        offset = .zero
                    }
                }
            }
    }

    /// Im Zoom verschiebt Ziehen den Ausschnitt, sonst blaettert ein
    /// waagerechter Wisch die Spalte.
    private func drag(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                guard scale > 1 else { return }
                let start = dragStartOffset ?? offset
                dragStartOffset = start
                offset = clampedOffset(
                    CGSize(width: start.width + value.translation.width,
                           height: start.height + value.translation.height),
                    in: size
                )
            }
            .onEnded { value in
                defer { dragStartOffset = nil }
                guard scale <= 1 else { return }
                let dx = value.translation.width
                guard abs(dx) > Self.swipeThreshold, abs(dx) > abs(value.translation.height) else { return }
                if dx < 0 { onSwipeLeft() } else { onSwipeRight() }
            }
    }

    /// Der Rand der Seite laesst sich nicht aus dem Bild schieben.
    private func clampedOffset(_ proposed: CGSize, in size: CGSize) -> CGSize {
        let maxX = size.width * (scale - 1) / 2
        let maxY = size.height * (scale - 1) / 2
        return CGSize(width: min(max(proposed.width, -maxX), maxX),
                      height: min(max(proposed.height, -maxY), maxY))
    }
}
