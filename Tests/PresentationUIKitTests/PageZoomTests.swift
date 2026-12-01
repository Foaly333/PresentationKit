//
//  PageZoomTests.swift
//  PresentationUIKitTests
//
//  Reine Zoom-Rechnung im kanonischen Seitenraum: Grenzen von Faktor und
//  Ausschnitt, Zoomen um einen Ankerpunkt, Verschieben, Stufen.
//

import CoreGraphics
import Testing
@testable import PresentationUIKit

@Suite("PageZoom")
struct PageZoomTests {

    private let page = CGSize(width: 1024, height: 768)

    // MARK: - Begrenzen

    @Test("Faktor wird auf 1 bis 5 begrenzt")
    func clamped_boundsScale() {
        #expect(PageZoom.clamped(scale: 9, origin: .zero, pageSize: page).scale == 5)
        #expect(PageZoom.clamped(scale: 0.3, origin: .zero, pageSize: page) == .identity)
    }

    @Test("Faktor 1 hat nie einen Versatz")
    func clamped_identityHasNoOffset() {
        let zoom = PageZoom.clamped(scale: 1, origin: CGPoint(x: 200, y: 100), pageSize: page)
        #expect(zoom == .identity)
        #expect(!zoom.isZoomed)
    }

    @Test("Der Ausschnitt bleibt vollstaendig auf der Seite", arguments: [
        CGPoint(x: -50, y: -50),
        CGPoint(x: 5000, y: 5000),
        CGPoint(x: 600, y: -10),
    ])
    func clamped_keepsVisibleRectOnPage(origin: CGPoint) {
        let zoom = PageZoom.clamped(scale: 2, origin: origin, pageSize: page)
        let visible = zoom.visibleRect(in: page)

        #expect(visible.minX >= 0)
        #expect(visible.minY >= 0)
        #expect(visible.maxX <= page.width + 0.001)
        #expect(visible.maxY <= page.height + 0.001)
    }

    // MARK: - Zoomen um einen Anker

    @Test("Zoomen haelt den Ankerpunkt an seiner Stelle")
    func zoomed_keepsAnchorStationary() {
        let anchor = CGPoint(x: 400, y: 300)
        let before = PageZoom.identity.framePoint(for: anchor)

        let zoom = PageZoom.identity.zoomed(by: 2, around: anchor, pageSize: page)

        #expect(zoom.scale == 2)
        let after = zoom.framePoint(for: anchor)
        #expect(abs(after.x - before.x) < 0.001)
        #expect(abs(after.y - before.y) < 0.001)
    }

    @Test("Zoomen am Rand verschiebt den Ausschnitt nicht ueber die Seite hinaus")
    func zoomed_atCornerStaysInBounds() {
        let zoom = PageZoom.identity.zoomed(by: 4, around: CGPoint(x: 1024, y: 768), pageSize: page)
        let visible = zoom.visibleRect(in: page)

        #expect(abs(visible.maxX - page.width) < 0.001)
        #expect(abs(visible.maxY - page.height) < 0.001)
    }

    @Test("Herauszoomen unter 1 hebt den Zoom auf")
    func zoomed_outBelowOneResets() {
        let zoomed = PageZoom.identity.zoomed(by: 3, around: CGPoint(x: 700, y: 500), pageSize: page)
        let back = zoomed.zoomed(by: 0.2, around: CGPoint(x: 700, y: 500), pageSize: page)

        #expect(back == .identity)
    }

    @Test("Ungueltige Faktoren sind wirkungslos", arguments: [0, -1, CGFloat.infinity, CGFloat.nan])
    func zoomed_ignoresInvalidFactors(factor: CGFloat) {
        let zoom = PageZoom.identity.zoomed(by: 2, around: CGPoint(x: 100, y: 100), pageSize: page)
        #expect(zoom.zoomed(by: factor, around: .zero, pageSize: page) == zoom)
    }

    // MARK: - Verschieben

    @Test("Verschieben ohne Zoom ist wirkungslos")
    func panned_withoutZoomIsNoOp() {
        #expect(PageZoom.identity.panned(by: CGSize(width: 50, height: 50), pageSize: page) == .identity)
    }

    @Test("Der Inhalt folgt den Fingern: Ziehen nach rechts zeigt mehr vom linken Rand")
    func panned_contentFollowsFingers() {
        let zoom = PageZoom.clamped(scale: 2, origin: CGPoint(x: 300, y: 200), pageSize: page)

        let moved = zoom.panned(by: CGSize(width: 40, height: -20), pageSize: page)

        #expect(moved.origin.x == 260)
        #expect(moved.origin.y == 220)
        #expect(moved.scale == 2)
    }

    @Test("Verschieben ueber den Rand hinaus wird am Folienrand gestoppt")
    func panned_stopsAtPageEdge() {
        let zoom = PageZoom.clamped(scale: 2, origin: CGPoint(x: 100, y: 100), pageSize: page)

        let moved = zoom.panned(by: CGSize(width: 1000, height: -1000), pageSize: page)

        #expect(moved.origin.x == 0)
        #expect(moved.origin.y == page.height / 2)
    }

    // MARK: - Stufen

    @Test("Stufen fuehren in festen Schritten bis 5 und zurueck auf 1")
    func steps_walkUpAndDown() {
        var zoom = PageZoom.identity
        var scales: [CGFloat] = []
        for _ in 0..<7 {
            zoom = zoom.steppedIn(pageSize: page)
            scales.append(zoom.scale)
        }
        #expect(scales == [1.5, 2, 3, 4, 5, 5, 5])

        for _ in 0..<6 { zoom = zoom.steppedOut(pageSize: page) }
        #expect(zoom == .identity)
    }

    @Test("Stufe von einem Zwischenwert springt auf die naechste Stufe")
    func steps_fromIntermediateScale() {
        let zoom = PageZoom.identity.zoomed(by: 2.4, around: CGPoint(x: 512, y: 384), pageSize: page)

        #expect(zoom.steppedIn(pageSize: page).scale == 3)
        #expect(zoom.steppedOut(pageSize: page).scale == 2)
    }

    @Test("Stufen zoomen um die Mitte des Ausschnitts")
    func steps_keepVisibleCenter() {
        let zoom = PageZoom.clamped(scale: 2, origin: CGPoint(x: 200, y: 100), pageSize: page)
        let center = zoom.visibleRect(in: page)

        let stepped = zoom.steppedIn(pageSize: page).visibleRect(in: page)

        #expect(abs(stepped.midX - center.midX) < 0.001)
        #expect(abs(stepped.midY - center.midY) < 0.001)
    }
}
