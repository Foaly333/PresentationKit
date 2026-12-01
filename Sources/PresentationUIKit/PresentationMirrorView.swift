//
//  PresentationMirrorView.swift
//  PresentationUIKit
//
//  Nicht-interaktive Spiegelansicht fuer das externe Display (Beamer):
//  zeigt die aktuelle Seite plus Live-Zeichnung aus dem gemeinsamen
//  `PresentationViewModel`, dazu Laserpointer und Arbeitsphasen-Countdown.
//  Blackout und Freeze wirken ausschliesslich hier – auf dem Geraet bleibt
//  das Live-Bild sichtbar. Der Ansichtsmodus des Geraets spielt hier keine
//  Rolle (immer nur die Folie); der Zoom dagegen schon: Der Beamer zeigt
//  denselben Ausschnitt wie das Geraet. Der eingefrorene Stand haelt den
//  Ausschnitt zum Zeitpunkt des Einfrierens fest.
//

import SwiftUI
import PencilKit

struct PresentationMirrorView: View {

    let viewModel: PresentationViewModel

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black.ignoresSafeArea()

                if viewModel.isBlackout {
                    // Blackout hat Vorrang vor Freeze.
                    Color.black.ignoresSafeArea()
                } else if viewModel.isFrozen, let snapshot = viewModel.freezeSnapshot {
                    Image(uiImage: snapshot)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                } else {
                    content(in: geometry.size)
                }

                if !viewModel.isBlackout {
                    SessionTimerOverlay(timer: viewModel.sessionTimer)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .padding(.top, 32)
                }

                // Quiz-Spiegel — lesend, Zustand kommt vom Geraet.
                if !viewModel.isBlackout, viewModel.activeQuiz != nil {
                    QuizMirrorView(viewModel: viewModel)
                        .transition(.opacity)
                }
            }
        }
    }

    /// Wie auf dem Geraet im kanonischen Rahmen layoutet und per
    /// `scaleEffect` eingepasst; die Ebenen transformiert der Zoom gemeinsam.
    /// Die Zeichnung wird dagegen nur fuer den sichtbaren Ausschnitt gerendert
    /// (in entsprechend hoeherer Aufloesung) und liegt ausserhalb der
    /// Transformation — so bleibt sie auch bei 5× scharf.
    private func content(in available: CGSize) -> some View {
        let canonical = viewModel.canonicalSize
        let zoom = viewModel.pageZoom
        let scale = Self.scaleFactor(for: canonical, in: available)
        return ZStack(alignment: .topLeading) {
            ZStack {
                pageBackground
                // Eingefuegte Bilder — dieselbe Ebene wie auf dem Geraet.
                PageImagesLayer(viewModel: viewModel)
                // Identische Abdeckflaechen wie auf dem Geraet — der Beamer
                // deckt auf, sobald auf dem Geraet aufgetippt wird.
                RevealMirrorOverlay(viewModel: viewModel)
            }
            .frame(width: canonical.width, height: canonical.height)
            .modifier(PageZoomEffect(zoom: zoom))

            if let drawingImage = renderedDrawing(zoom: zoom) {
                Image(uiImage: drawingImage)
                    .resizable()
                    .frame(width: canonical.width, height: canonical.height)
            }
            // Der Punkt liegt im kanonischen Raum und zeigt dorthin, wo auf
            // dem Geraet getippt wird; er waechst beim Zoomen nicht mit.
            if let point = viewModel.laserPointerPosition {
                LaserPointerDotView(position: zoom.framePoint(for: point))
            }
        }
        .frame(width: canonical.width, height: canonical.height)
        .clipped()
        .scaleEffect(scale)
        .frame(width: available.width, height: available.height)
    }

    private static func scaleFactor(for canonical: CGSize, in available: CGSize) -> CGFloat {
        guard available.width > 0, available.height > 0,
              canonical.width > 0, canonical.height > 0 else { return 1 }
        return min(available.width / canonical.width, available.height / canonical.height)
    }

    @ViewBuilder
    private var pageBackground: some View {
        if let image = viewModel.currentBaseImage {
            Image(uiImage: image)
                .resizable()
        } else {
            Color.white
        }
    }

    /// Rendert die Live-Zeichnung im kanonischen Seitenraum – dadurch liegen
    /// die Striche auf dem Beamer exakt an derselben Stelle wie auf dem Geraet.
    /// Im Zoom nur den sichtbaren Ausschnitt, mit dem Zoomfaktor hochgerechnet
    /// (gleiche Pixelzahl wie ohne Zoom).
    private func renderedDrawing(zoom: PageZoom) -> UIImage? {
        guard !viewModel.currentDrawing.strokes.isEmpty else { return nil }
        return viewModel.currentDrawing.image(
            from: zoom.visibleRect(in: viewModel.canonicalSize),
            scale: 2 * zoom.scale
        )
    }
}
