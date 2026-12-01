//
//  CompanionColumnViewModelTests.swift
//  PresentationUIKitTests
//
//  Begleitspalte im PresentationViewModel: Verfuegbarkeit des Modus mit und
//  ohne Companion, gemerkte Wahl, unabhaengiges Blaettern mit Grenzen,
//  Positionsregel beim Seitenwechsel, Gruppenwechsel und Seiten ohne
//  Begleitseiten.
//

import Foundation
import Testing
import UIKit
@testable import PresentationCoreKit
@testable import PresentationUIKit

@Suite("PresentationViewModel – Begleitspalte")
@MainActor
struct CompanionColumnViewModelTests {

    private let defaults: UserDefaults

    init() throws {
        defaults = try #require(UserDefaults(suiteName: "PresentationKitTests.\(UUID().uuidString)"))
    }

    // MARK: - Hilfsfunktionen

    /// Begleitseiten einer Praesentationsseite: Gruppe, Anzahl, Startindex.
    private struct Entry {
        let group: String
        let count: Int
        let start: Int
    }

    private static func pages(_ count: Int) -> [TransientPresentationPage] {
        (0..<count).map { TransientPresentationPage(order: $0) }
    }

    private static func pngData(color: UIColor = .red) -> Data {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4))
        return renderer.pngData { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        }
    }

    /// Companion, der je Seitenindex die Eintraege liefert (nil = keine Begleitseiten).
    private static func companion(
        pages: [TransientPresentationPage],
        entries: [Entry?],
        emptyMessage: String? = nil
    ) -> PresentationCompanion {
        var table: [UUID: Entry] = [:]
        for (page, entry) in zip(pages, entries) {
            table[page.id] = entry
        }
        return PresentationCompanion(title: "Lösung", systemImage: "checkmark.seal",
                                     emptyMessage: emptyMessage) { page in
            guard let entry = table[page.id] else { return nil }
            return CompanionPages(
                groupID: entry.group,
                images: Array(repeating: pngData(), count: entry.count),
                startIndex: entry.start
            )
        }
    }

    private func makeSut(
        pages: [TransientPresentationPage],
        companion: PresentationCompanion?,
        allowsPresenterLayouts: Bool = true
    ) -> PresentationViewModel {
        let sut = PresentationViewModel(
            pages: pages,
            store: TransientPresentationStore(),
            saveDelay: .zero,
            allowsPresenterLayouts: allowsPresenterLayouts,
            layoutDefaults: defaults,
            companion: companion
        )
        sut.start()
        return sut
    }

    // MARK: - Verfuegbarkeit des Modus

    @Test("Ohne Companion fehlt die Begleitspalte und laesst sich nicht waehlen")
    func withoutCompanion_modeIsUnavailable() {
        let sut = makeSut(pages: Self.pages(2), companion: nil)

        sut.selectPresenterLayout(.companion)

        #expect(!sut.availablePresenterLayouts.contains(.companion))
        #expect(sut.presenterLayout == .fullscreen)
        #expect(sut.effectiveLayout(isRegularWidth: true) == .fullscreen)
    }

    @Test("Mit Companion gibt es vier Modi; Name und Symbol kommen vom Companion")
    func withCompanion_modeIsAvailable() {
        let pages = Self.pages(2)
        let sut = makeSut(pages: pages, companion: Self.companion(
            pages: pages, entries: [Entry(group: "A", count: 2, start: 0), nil]
        ))

        sut.selectPresenterLayout(.companion)

        #expect(sut.availablePresenterLayouts == [.fullscreen, .preview, .director, .companion])
        #expect(sut.effectiveLayout(isRegularWidth: true) == .companion)
        #expect(sut.effectiveLayout(isRegularWidth: false) == .fullscreen)
        #expect(sut.title(for: .companion) == "Lösung")
        #expect(sut.systemImage(for: .companion) == "checkmark.seal")
        #expect(sut.title(for: .director) == PresenterLayout.director.title)
    }

    @Test("Abgeschaltete Modi: auch mit Companion keine Begleitspalte")
    func disabledLayouts_ignoreCompanion() {
        let pages = Self.pages(1)
        let sut = makeSut(pages: pages,
                          companion: Self.companion(pages: pages, entries: [Entry(group: "A", count: 1, start: 0)]),
                          allowsPresenterLayouts: false)

        sut.selectPresenterLayout(.companion)

        #expect(sut.effectiveLayout(isRegularWidth: true) == .fullscreen)
    }

    // MARK: - Gemerkte Wahl

    @Test("Gemerkte Begleitspalte ohne Companion: mit Beamer gilt Vollbild")
    func rememberedCompanion_withoutCompanionIsFullscreen() {
        defaults.set(PresenterLayout.companion.rawValue, forKey: PresentationViewModel.presenterLayoutDefaultsKey)
        let sut = makeSut(pages: Self.pages(2), companion: nil)

        sut.reportExternalDisplay(connected: true)

        #expect(sut.rememberedPresenterLayout == .fullscreen)
        #expect(sut.presenterLayout == .fullscreen)
    }

    @Test("Gemerkte Begleitspalte mit Companion: mit Beamer startet sie")
    func rememberedCompanion_withCompanionApplies() {
        defaults.set(PresenterLayout.companion.rawValue, forKey: PresentationViewModel.presenterLayoutDefaultsKey)
        let pages = Self.pages(1)
        let sut = makeSut(pages: pages, companion: Self.companion(
            pages: pages, entries: [Entry(group: "A", count: 1, start: 0)]
        ))

        #expect(sut.presenterLayout == .fullscreen)
        sut.reportExternalDisplay(connected: true)

        #expect(sut.presenterLayout == .companion)
    }

    // MARK: - Unabhaengiges Blaettern

    @Test("Blaettern in der Spalte bleibt in den Grenzen und laesst die Praesentation stehen")
    func browsing_isIndependentAndBounded() {
        let pages = Self.pages(2)
        let sut = makeSut(pages: pages, companion: Self.companion(
            pages: pages, entries: [Entry(group: "A", count: 3, start: 0), Entry(group: "A", count: 3, start: 1)]
        ))

        sut.showPreviousCompanionPage()
        #expect(sut.companionBrowser.index == 0)

        sut.showNextCompanionPage()
        sut.showNextCompanionPage()
        sut.showNextCompanionPage()

        #expect(sut.companionBrowser.index == 2)
        #expect(!sut.companionBrowser.canGoForward)
        #expect(sut.companionBrowser.canGoBack)
        #expect(sut.companionPageLabel == "3 / 3")
        #expect(sut.currentIndex == 0)
    }

    @Test("Blaettern der Praesentation aendert die Spalte nur nach der Positionsregel")
    func presentationPaging_followsStartIndex() {
        let pages = Self.pages(3)
        let sut = makeSut(pages: pages, companion: Self.companion(
            pages: pages,
            entries: [Entry(group: "A", count: 4, start: 0),
                      Entry(group: "A", count: 4, start: 2),
                      Entry(group: "A", count: 4, start: 2)]
        ))

        sut.showNextPage()

        #expect(sut.companionBrowser.index == 2)
        #expect(sut.companionPageLabel == "3 / 4")
    }

    // MARK: - Positionsregel

    @Test("Selbst geblaettert und gleicher Startindex: Position bleibt")
    func ownBrowsing_sameStart_keepsPosition() {
        let pages = Self.pages(2)
        let sut = makeSut(pages: pages, companion: Self.companion(
            pages: pages, entries: [Entry(group: "A", count: 4, start: 1), Entry(group: "A", count: 4, start: 1)]
        ))

        sut.showNextCompanionPage()
        sut.showNextCompanionPage()
        sut.showNextPage()

        #expect(sut.companionBrowser.index == 3)
    }

    @Test("Selbst geblaettert, aber neuer Startindex: Sprung auf den neuen Start")
    func ownBrowsing_newStart_jumpsToStart() {
        let pages = Self.pages(2)
        let sut = makeSut(pages: pages, companion: Self.companion(
            pages: pages, entries: [Entry(group: "A", count: 5, start: 0), Entry(group: "A", count: 5, start: 3)]
        ))

        sut.showNextCompanionPage()
        sut.showNextPage()

        #expect(sut.companionBrowser.index == 3)
        #expect(!sut.companionBrowser.hasBrowsed)
    }

    @Test("Nicht geblaettert: Zurueckblaettern springt auf den Startindex der Seite")
    func noBrowsing_backPaging_usesStart() {
        let pages = Self.pages(2)
        let sut = makeSut(pages: pages, companion: Self.companion(
            pages: pages, entries: [Entry(group: "A", count: 3, start: 0), Entry(group: "A", count: 3, start: 2)]
        ))

        sut.showNextPage()
        sut.showPreviousPage()

        #expect(sut.companionBrowser.index == 0)
    }

    @Test("Gruppenwechsel: Startindex der neuen Gruppe, Blaettern vergessen")
    func groupChange_resetsToNewStart() {
        let pages = Self.pages(2)
        let sut = makeSut(pages: pages, companion: Self.companion(
            pages: pages, entries: [Entry(group: "A", count: 3, start: 0), Entry(group: "B", count: 2, start: 0)]
        ))

        sut.showNextCompanionPage()
        sut.showNextPage()

        #expect(sut.companionBrowser.groupID == "B")
        #expect(sut.companionBrowser.index == 0)
        #expect(!sut.companionBrowser.hasBrowsed)
        #expect(sut.companionPageLabel == "1 / 2")
    }

    @Test("Startindex ausserhalb der Seitenzahl wird begrenzt")
    func startIndex_isClamped() {
        let pages = Self.pages(1)
        let sut = makeSut(pages: pages, companion: Self.companion(
            pages: pages, entries: [Entry(group: "A", count: 2, start: 7)]
        ))

        #expect(sut.companionBrowser.index == 1)
    }

    // MARK: - Leere Seiten

    @Test("Seite ohne Begleitseiten: Hinweis statt Bild, Standardtext ohne eigenen Hinweis")
    func emptyPage_showsDefaultHint() {
        let pages = Self.pages(1)
        let sut = makeSut(pages: pages, companion: Self.companion(pages: pages, entries: [nil]))

        #expect(sut.companionImageKey == nil)
        #expect(sut.companionPageLabel == nil)
        #expect(!sut.companionBrowser.canGoForward)
        #expect(sut.companionEmptyMessage == localized("Keine Begleitseite zu dieser Seite."))
    }

    @Test("Seite ohne Begleitseiten zeigt den Hinweis des Companions; null Seiten gelten als leer")
    func emptyPage_usesCompanionHint() {
        let pages = Self.pages(2)
        let sut = makeSut(pages: pages, companion: Self.companion(
            pages: pages, entries: [Entry(group: "A", count: 0, start: 0), nil],
            emptyMessage: "Keine Lösung zu dieser Seite."
        ))

        #expect(sut.companionImageKey == nil)
        #expect(sut.companionEmptyMessage == "Keine Lösung zu dieser Seite.")
    }

    @Test("Eine Seite ohne Begleitseiten dazwischen behaelt die Position der Gruppe")
    func emptyPageInBetween_keepsGroupPosition() {
        let pages = Self.pages(3)
        let sut = makeSut(pages: pages, companion: Self.companion(
            pages: pages,
            entries: [Entry(group: "A", count: 3, start: 0), nil, Entry(group: "A", count: 3, start: 0)]
        ))

        sut.showNextCompanionPage()
        sut.showNextPage()
        #expect(sut.companionImageKey == nil)
        sut.showNextCompanionPage()
        sut.showNextPage()

        #expect(sut.companionBrowser.index == 1)
    }

    // MARK: - Bild

    @Test("Das Bild der gezeigten Begleitseite wird geladen und passt zum Schluessel")
    func loadImage_matchesKey() async {
        let pages = Self.pages(1)
        let sut = makeSut(pages: pages, companion: Self.companion(
            pages: pages, entries: [Entry(group: "A", count: 2, start: 0)]
        ))

        await sut.loadCompanionImage()
        #expect(sut.currentCompanionImage != nil)

        sut.showNextCompanionPage()
        #expect(sut.currentCompanionImage == nil)
        await sut.loadCompanionImage()
        #expect(sut.currentCompanionImage != nil)
    }
}
