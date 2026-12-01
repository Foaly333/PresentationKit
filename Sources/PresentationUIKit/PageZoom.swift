//
//  PageZoom.swift
//  PresentationUIKit
//
//  Zoom der aktuellen Seite: Faktor und Ausschnitt im kanonischen Seitenraum.
//  Der Zoom ist Teil des Praesentationszustands (Geraet und Beamer zeigen
//  denselben Ausschnitt), gilt je Seite und wird nicht gespeichert. Alle
//  Rechenschritte sind reine Funktionen auf dem Wert — die Gesten und
//  Tastenkuerzel melden nur Faktor, Ankerpunkt bzw. Verschiebung.
//

import CoreGraphics
import SwiftUI

/// Zoomfaktor und sichtbarer Ausschnitt einer Seite.
///
/// `origin` ist die linke obere Ecke des sichtbaren Ausschnitts im
/// kanonischen Seitenraum; der Ausschnitt ist `pageSize / scale` gross.
/// Ein Seitenpunkt `p` erscheint im (ungezoomten) Seitenrahmen an
/// `(p - origin) * scale`.
nonisolated struct PageZoom: Equatable, Sendable {

    static let minimumScale: CGFloat = 1
    static let maximumScale: CGFloat = 5
    /// Stufen fuer ⌘+ und ⌘−.
    static let steps: [CGFloat] = [1, 1.5, 2, 3, 4, 5]
    /// Unterhalb dieser Abweichung von 1 gilt der Zoom als aufgehoben.
    private static let tolerance: CGFloat = 0.01

    private(set) var scale: CGFloat = 1
    private(set) var origin: CGPoint = .zero

    static let identity = PageZoom()

    /// true bei Faktor > 1 — dann ruht das Blaettern per Wischgeste.
    var isZoomed: Bool { scale > Self.minimumScale + Self.tolerance }

    /// Sichtbarer Ausschnitt im kanonischen Seitenraum.
    func visibleRect(in pageSize: CGSize) -> CGRect {
        CGRect(x: origin.x, y: origin.y,
               width: pageSize.width / scale, height: pageSize.height / scale)
    }

    /// Lage eines Seitenpunkts im ungezoomten Seitenrahmen (fuer Elemente,
    /// die nicht mitskaliert werden sollen, z. B. den Laserpointer-Punkt).
    func framePoint(for pagePoint: CGPoint) -> CGPoint {
        CGPoint(x: (pagePoint.x - origin.x) * scale,
                y: (pagePoint.y - origin.y) * scale)
    }

    // MARK: - Begrenzen

    /// Begrenzt Faktor auf 1…5 und den Ausschnitt so, dass er vollstaendig auf
    /// der Seite liegt — der Folienrand laesst sich nicht ins Bild schieben.
    /// Faktor 1 hat nie einen Versatz.
    static func clamped(scale: CGFloat, origin: CGPoint, pageSize: CGSize) -> PageZoom {
        guard scale.isFinite, origin.x.isFinite, origin.y.isFinite,
              pageSize.width > 0, pageSize.height > 0 else { return .identity }
        let bounded = min(max(scale, minimumScale), maximumScale)
        guard bounded > minimumScale + tolerance else { return .identity }
        let maxX = pageSize.width - pageSize.width / bounded
        let maxY = pageSize.height - pageSize.height / bounded
        var result = PageZoom()
        result.scale = bounded
        result.origin = CGPoint(x: min(max(origin.x, 0), maxX),
                                y: min(max(origin.y, 0), maxY))
        return result
    }

    // MARK: - Zoomen und Verschieben

    /// Zoomt um `factor` (relativ zum aktuellen Faktor); der Seitenpunkt
    /// `anchor` bleibt an seiner Bildschirmstelle, soweit die Grenzen es zulassen.
    func zoomed(by factor: CGFloat, around anchor: CGPoint, pageSize: CGSize) -> PageZoom {
        guard factor.isFinite, factor > 0 else { return self }
        let newScale = min(max(scale * factor, Self.minimumScale), Self.maximumScale)
        // (anchor - origin) * scale == (anchor - newOrigin) * newScale
        let ratio = scale / newScale
        let newOrigin = CGPoint(x: anchor.x - (anchor.x - origin.x) * ratio,
                                y: anchor.y - (anchor.y - origin.y) * ratio)
        return Self.clamped(scale: newScale, origin: newOrigin, pageSize: pageSize)
    }

    /// Verschiebt den Ausschnitt; `delta` ist die Fingerbewegung in
    /// Seitenpunkten — der Inhalt folgt den Fingern. Ohne Zoom wirkungslos.
    func panned(by delta: CGSize, pageSize: CGSize) -> PageZoom {
        guard isZoomed else { return self }
        return Self.clamped(
            scale: scale,
            origin: CGPoint(x: origin.x - delta.width, y: origin.y - delta.height),
            pageSize: pageSize
        )
    }

    /// Naechste groessere Stufe, um die Mitte des Ausschnitts.
    func steppedIn(pageSize: CGSize) -> PageZoom {
        guard let next = Self.steps.first(where: { $0 > scale + Self.tolerance }) else { return self }
        return zoomed(by: next / scale, around: center(in: pageSize), pageSize: pageSize)
    }

    /// Naechste kleinere Stufe, um die Mitte des Ausschnitts.
    func steppedOut(pageSize: CGSize) -> PageZoom {
        guard let previous = Self.steps.last(where: { $0 < scale - Self.tolerance }) else { return self }
        return zoomed(by: previous / scale, around: center(in: pageSize), pageSize: pageSize)
    }

    private func center(in pageSize: CGSize) -> CGPoint {
        let rect = visibleRect(in: pageSize)
        return CGPoint(x: rect.midX, y: rect.midY)
    }
}

// MARK: - Darstellung

/// Wendet den Zoom auf eine Ebene im kanonischen Seitenrahmen an: skaliert um
/// die linke obere Ecke und verschiebt den Ausschnitt in den Rahmen. Der
/// Aufrufer beschneidet anschliessend auf den Seitenrahmen. Eingaben in den
/// transformierten Ebenen bleiben kanonisch (die Transformation wird beim
/// Hit-Testing invertiert).
struct PageZoomEffect: ViewModifier {
    let zoom: PageZoom

    func body(content: Content) -> some View {
        content
            .scaleEffect(zoom.scale, anchor: .topLeading)
            .offset(x: -zoom.origin.x * zoom.scale, y: -zoom.origin.y * zoom.scale)
    }
}
