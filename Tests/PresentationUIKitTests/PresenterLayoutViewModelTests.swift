//
//  PresenterLayoutViewModelTests.swift
//  PresentationUIKitTests
//
//  Ansichtsmodi, naechste Folie/Phase, Soll-Abgleich und Zoom im
//  PresentationViewModel. Die gemerkte Wahl liegt je Test in einer eigenen
//  UserDefaults-Suite, damit Tests sich nicht gegenseitig beeinflussen.
//

import Foundation
import PencilKit
import Testing
import UIKit
@testable import PresentationCoreKit
@testable import PresentationUIKit

@Suite("PresentationViewModel – Ansichtsmodi, Vorschau, Regie, Zoom")
@MainActor
struct PresenterLayoutViewModelTests {

    private let defaults: UserDefaults

    init() throws {
        defaults = try #require(UserDefaults(suiteName: "PresentationKitTests.\(UUID().uuidString)"))
    }

    // MARK: - Hilfsfunktionen

    private static func pages(_ count: Int) -> [TransientPresentationPage] {
        (0..<count).map { TransientPresentationPage(order: $0) }
    }

    private static func item(_ title: String, minutes: Int = 15) -> AgendaItem {
        AgendaItem(id: UUID(), title: title, detail: "Beschreibung \(title)", form: "Plenum",
                   durationMinutes: minutes, materialTitles: ["Material \(title)"])
    }

    private static func context(for item: AgendaItem) -> Data? {
        PageContext(id: item.id, title: item.title, detail: item.detail, form: item.form).encoded()
    }

    private func makeSut(
        pages: [TransientPresentationPage],
        store: PresentationPageStore = TransientPresentationStore(),
        agenda: [AgendaItem]? = nil,
        allowsPresenterLayouts: Bool = true,
        companion: PresentationCompanion? = nil
    ) -> PresentationViewModel {
        let sut = PresentationViewModel(
            pages: pages,
            store: store,
            agendaInput: agenda.map {
                (items: $0, slotIntervals: [DateInterval(start: Self.sessionStart, duration: 2700)])
            },
            saveDelay: .zero,
            allowsPresenterLayouts: allowsPresenterLayouts,
            layoutDefaults: defaults,
            companion: companion
        )
        sut.start()
        return sut
    }

    private static let sessionStart = Date(timeIntervalSince1970: 1_755_000_000)

    private static func drawing() -> PKDrawing {
        let points = [CGPoint(x: 10, y: 10), CGPoint(x: 200, y: 150)].map {
            PKStrokePoint(location: $0, timeOffset: 0, size: CGSize(width: 6, height: 6),
                          opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        let path = PKStrokePath(controlPoints: points, creationDate: .now)
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black), path: path)])
    }

    // MARK: - Startmodus und gemerkte Wahl

    @Test("Ohne Beamer startet die Praesentation in Vollbild, auch wenn Regie gemerkt ist")
    func start_withoutDisplayIsFullscreen() {
        defaults.set(PresenterLayout.director.rawValue, forKey: PresentationViewModel.presenterLayoutDefaultsKey)

        let sut = makeSut(pages: Self.pages(2))

        #expect(sut.presenterLayout == .fullscreen)
        #expect(sut.effectiveLayout(isRegularWidth: true) == .fullscreen)
    }

    @Test("Verbindet sich der Beamer, zieht der gemerkte Modus nach")
    func displayConnect_appliesRememberedLayout() {
        defaults.set(PresenterLayout.director.rawValue, forKey: PresentationViewModel.presenterLayoutDefaultsKey)
        let sut = makeSut(pages: Self.pages(2))

        sut.reportExternalDisplay(connected: true)

        #expect(sut.presenterLayout == .director)
    }

    @Test("Nach eigener Wahl in der Sitzung aendert der Beamer den Modus nicht mehr")
    func displayConnect_respectsChoiceInSession() {
        defaults.set(PresenterLayout.director.rawValue, forKey: PresentationViewModel.presenterLayoutDefaultsKey)
        let sut = makeSut(pages: Self.pages(2))

        sut.selectPresenterLayout(.preview)
        sut.reportExternalDisplay(connected: true)
        sut.reportExternalDisplay(connected: false)

        #expect(sut.presenterLayout == .preview)
    }

    @Test("Trennen des Beamers ohne eigene Wahl kehrt zu Vollbild zurueck")
    func displayDisconnect_withoutChoiceReturnsToFullscreen() {
        defaults.set(PresenterLayout.preview.rawValue, forKey: PresentationViewModel.presenterLayoutDefaultsKey)
        let sut = makeSut(pages: Self.pages(2))

        sut.reportExternalDisplay(connected: true)
        sut.reportExternalDisplay(connected: false)

        #expect(sut.presenterLayout == .fullscreen)
    }

    @Test("Die Wahl wirkt sofort und wird fuer die naechste Sitzung gemerkt")
    func select_isRemembered() {
        let first = makeSut(pages: Self.pages(2))
        first.selectPresenterLayout(.director)
        #expect(first.presenterLayout == .director)

        let second = makeSut(pages: Self.pages(2))
        #expect(second.rememberedPresenterLayout == .director)
        second.reportExternalDisplay(connected: true)
        #expect(second.presenterLayout == .director)
    }

    @Test("Ohne gemerkte oder mit unlesbarer Wahl gilt Vollbild")
    func remembered_defaultsToFullscreen() {
        let sut = makeSut(pages: Self.pages(1))
        #expect(sut.rememberedPresenterLayout == .fullscreen)

        defaults.set("kaputt", forKey: PresentationViewModel.presenterLayoutDefaultsKey)
        #expect(sut.rememberedPresenterLayout == .fullscreen)
    }

    @Test("Bei kompakter Breite ist immer Vollbild wirksam", arguments: PresenterLayout.allCases)
    func effectiveLayout_compactIsFullscreen(layout: PresenterLayout) {
        // Mit Companion, sonst ist die Begleitspalte nicht waehlbar.
        let companion = PresentationCompanion(title: "Begleitung", systemImage: "doc") { _ in nil }
        let sut = makeSut(pages: Self.pages(1), companion: companion)
        sut.selectPresenterLayout(layout)

        #expect(sut.effectiveLayout(isRegularWidth: false) == .fullscreen)
        #expect(sut.effectiveLayout(isRegularWidth: true) == layout)
    }

    @Test("Abgeschaltete Modi: immer Vollbild, keine Wahl, nichts gemerkt")
    func disabledLayouts_stayFullscreen() {
        defaults.set(PresenterLayout.director.rawValue, forKey: PresentationViewModel.presenterLayoutDefaultsKey)
        let sut = makeSut(pages: Self.pages(1), allowsPresenterLayouts: false)

        sut.reportExternalDisplay(connected: true)
        sut.selectPresenterLayout(.preview)

        #expect(sut.presenterLayout == .fullscreen)
        #expect(sut.effectiveLayout(isRegularWidth: true) == .fullscreen)
        #expect(defaults.string(forKey: PresentationViewModel.presenterLayoutDefaultsKey) == PresenterLayout.director.rawValue)
    }

    // MARK: - Naechste Folie

    @Test("nextPage folgt dem Blaettern und ist auf der letzten Seite nil")
    func nextPage_followsNavigation() {
        let pages = Self.pages(3)
        let sut = makeSut(pages: pages)

        #expect(sut.nextPage === pages[1])
        sut.showNextPage()
        #expect(sut.nextPage === pages[2])
        sut.showNextPage()
        #expect(sut.nextPage == nil)
    }

    @Test("Jeder Seitenwechsel markiert die Vorschau als veraltet")
    func nextPagePreviewRevision_bumpsOnNavigation() {
        let sut = makeSut(pages: Self.pages(3))
        let start = sut.nextPagePreviewRevision

        sut.showNextPage()
        #expect(sut.nextPagePreviewRevision > start)

        let afterMove = sut.nextPagePreviewRevision
        sut.insertWhiteboardPage()
        #expect(sut.nextPagePreviewRevision > afterMove)
    }

    @Test("Verspaetete Zeichnung der verlassenen Seite markiert die Vorschau als veraltet")
    func nextPagePreviewRevision_bumpsOnDepartedDrawing() {
        let pages = Self.pages(3)
        let sut = makeSut(pages: pages)
        sut.showNextPage()
        let departedVersion = sut.drawingVersion
        sut.showPreviousPage()
        let revision = sut.nextPagePreviewRevision

        // Meldung des Canvas von Seite 2 trifft nach dem Zurueckblaettern ein.
        sut.updateDrawing(Self.drawing(), version: departedVersion)

        #expect(sut.nextPagePreviewRevision > revision)
        #expect(!pages[1].drawingData.isEmpty)
    }

    @Test("Vorschau der Folgeseite enthaelt deren gespeicherte Annotationen")
    func loadNextPagePreview_rendersNextPage() async throws {
        let pages = Self.pages(2)
        pages[1].drawingData = Self.drawing().dataRepresentation()
        let sut = makeSut(pages: pages)

        await sut.loadNextPagePreview()

        let image = try #require(sut.nextPagePreviewImage)
        #expect(image.size.width == PresentationViewModel.canonicalWidth)
        #expect(sut.nextPagePreview?.pageID == pages[1].id)
    }

    @Test("Nach dem Blaettern passt die alte Vorschau nicht mehr")
    func nextPagePreviewImage_staleAfterNavigation() async {
        let sut = makeSut(pages: Self.pages(3))
        await sut.loadNextPagePreview()
        #expect(sut.nextPagePreviewImage != nil)

        sut.showNextPage()

        #expect(sut.nextPagePreviewImage == nil)
    }

    @Test("Auf der letzten Seite gibt es keine Vorschau")
    func loadNextPagePreview_lastPage() async {
        let sut = makeSut(pages: Self.pages(1))

        await sut.loadNextPagePreview()

        #expect(sut.nextPagePreview == nil)
        #expect(sut.nextPagePreviewImage == nil)
    }

    @Test("Das Vorschau-Rendering zeichnet die Bild-Elemente der Folgeseite")
    func renderPagePreview_drawsImageElements() async throws {
        let red = UIGraphicsImageRenderer(size: CGSize(width: 10, height: 10)).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 10, height: 10))
        }
        let input = PagePreviewInput(
            baseImageData: Data(),
            drawingData: Data(),
            images: [.init(data: try #require(red.pngData()), frame: CGRect(x: 0, y: 0, width: 512, height: 384))]
        )

        let image = try #require(await PresentationViewModel.renderPagePreview(input, width: 1024))
        let cgImage = try #require(image.cgImage)

        #expect(cgImage.width == 1024)
        #expect(cgImage.height == 768)
    }

    // MARK: - Regie: Phase, naechste Phase, Soll-Abgleich

    @Test("Gezeigte Phase traegt Materialtitel und Dauer des passenden Agenda-Punkts")
    func currentPhase_mergesAgendaItem() {
        let items = [Self.item("Einstieg", minutes: 10), Self.item("Erarbeitung")]
        let pages = Self.pages(2)
        pages[0].contextData = Self.context(for: items[0])
        let sut = makeSut(pages: pages, agenda: items)

        #expect(sut.currentAgendaItem == items[0])
        #expect(sut.currentPhase?.title == "Einstieg")
        #expect(sut.currentPhase?.durationMinutes == 10)
        #expect(sut.currentPhase?.materialTitles == ["Material Einstieg"])
    }

    @Test("Ohne Seitenkontext gibt es keine gezeigte Phase")
    func currentPhase_withoutContextIsNil() {
        let sut = makeSut(pages: Self.pages(2), agenda: [Self.item("Einstieg")])

        #expect(sut.currentPhase == nil)
    }

    @Test("Naechste Phase kommt aus der Agenda, auch ohne eigene Folien")
    func nextPhase_fromAgenda() {
        let items = [Self.item("Einstieg"), Self.item("Pause ohne Folie"), Self.item("Sicherung")]
        let pages = Self.pages(2)
        pages[0].contextData = Self.context(for: items[0])
        pages[1].contextData = Self.context(for: items[2])
        let sut = makeSut(pages: pages, agenda: items)

        #expect(sut.nextPhase?.title == "Pause ohne Folie")
        sut.showNextPage()
        #expect(sut.nextPhase == nil)
    }

    @Test("Ohne Agenda faellt die naechste Phase auf die Seitenfolge zurueck")
    func nextPhase_fromPagesWithoutAgenda() {
        let einstieg = Self.item("Einstieg")
        let sicherung = Self.item("Sicherung")
        let pages = Self.pages(4)
        pages[0].contextData = Self.context(for: einstieg)
        pages[1].contextData = Self.context(for: einstieg)
        pages[3].contextData = Self.context(for: sicherung)
        let sut = makeSut(pages: pages)

        #expect(sut.nextPhase?.title == "Sicherung")
        #expect(sut.nextPhase?.durationMinutes == nil)
        sut.jump(to: 3)
        #expect(sut.nextPhase == nil)
    }

    @Test("Vor dem ersten Kontext ist die erste Agenda-Phase die naechste")
    func nextPhase_beforeFirstContext() {
        let items = [Self.item("Einstieg"), Self.item("Erarbeitung")]
        let sut = makeSut(pages: Self.pages(2), agenda: items)

        #expect(sut.nextPhase?.title == "Einstieg")
    }

    @Test("Soll-Abgleich: gezeigte Phase hinter, im und vor dem Soll")
    func scheduleDeviation_followsShownPhase() throws {
        let items = [Self.item("Einstieg"), Self.item("Erarbeitung"), Self.item("Sicherung")]
        let pages = Self.pages(3)
        for (page, item) in zip(pages, items) { page.contextData = Self.context(for: item) }
        let sut = makeSut(pages: pages, agenda: items)
        // 20 Minuten nach Beginn: laut Plan „Erarbeitung“ (15–30).
        let status = try #require(sut.agendaStatus(now: Self.sessionStart.addingTimeInterval(20 * 60)))

        #expect(sut.scheduleDeviation(for: status) == .behind(phases: 1))
        sut.showNextPage()
        #expect(sut.scheduleDeviation(for: status) == .onSchedule)
        sut.showNextPage()
        #expect(sut.scheduleDeviation(for: status) == .ahead(phases: 1))
    }

    @Test("Ohne Kontext gibt es keinen Soll-Abgleich")
    func scheduleDeviation_withoutContextIsNil() throws {
        let sut = makeSut(pages: Self.pages(1), agenda: [Self.item("Einstieg")])
        let status = try #require(sut.agendaStatus(now: Self.sessionStart.addingTimeInterval(60)))

        #expect(sut.scheduleDeviation(for: status) == nil)
    }

    // MARK: - Zoom

    @Test("Pinch zoomt um den Anker, Verschieben bewegt den Ausschnitt")
    func zoom_pinchAndPan() {
        let sut = makeSut(pages: Self.pages(1))

        sut.zoom(by: 2, around: CGPoint(x: 512, y: 384))
        #expect(sut.pageZoom.scale == 2)
        let origin = sut.pageZoom.origin

        sut.panZoom(by: CGSize(width: 10, height: 10))
        #expect(sut.pageZoom.origin.x == origin.x - 10)
        #expect(sut.pageZoom.origin.y == origin.y - 10)
    }

    @Test("Seitenwechsel und Whiteboard-Einfuegen setzen den Zoom zurueck")
    func zoom_resetsOnPageChange() {
        let sut = makeSut(pages: Self.pages(3))

        sut.zoomIn()
        #expect(sut.pageZoom.isZoomed)
        sut.showNextPage()
        #expect(sut.pageZoom == .identity)

        sut.zoomIn()
        sut.insertWhiteboardPage()
        #expect(sut.pageZoom == .identity)

        sut.zoomIn()
        sut.jump(to: 0)
        #expect(sut.pageZoom == .identity)
    }

    @Test("⌘+, ⌘− und ⌘0")
    func zoom_steps() {
        let sut = makeSut(pages: Self.pages(1))

        sut.zoomIn()
        sut.zoomIn()
        #expect(sut.pageZoom.scale == 2)
        sut.zoomOut()
        #expect(sut.pageZoom.scale == 1.5)
        sut.resetZoom()
        #expect(sut.pageZoom == .identity)
    }

    @Test("Einfrieren im Zoom haelt den sichtbaren Ausschnitt in Seitengroesse fest")
    func freeze_capturesZoomedSection() throws {
        let sut = makeSut(pages: Self.pages(1))
        sut.reportExternalDisplay(connected: true)
        sut.zoom(by: 3, around: CGPoint(x: 100, y: 100))

        sut.setFrozen(true)

        let snapshot = try #require(sut.freezeSnapshot)
        #expect(snapshot.size == sut.canonicalSize)
    }
}
