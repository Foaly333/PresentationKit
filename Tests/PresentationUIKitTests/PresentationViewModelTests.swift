//
//  PresentationViewModelTests.swift
//  PresentationUIKitTests
//
//  Gemeinsamer Praesentations-Zustand – Seitennavigation, Whiteboard-Einfuegen,
//  Persistenz der PencilKit-Zeichnungen, Bild-Elemente, Agenda und Kontext.
//  Alle Tests laufen gegen den Transient-Store; das Zusammenspiel mit einem
//  persistierenden Store deckt die konsumierende App ab.
//

import Testing
import CoreGraphics
import Foundation
import PencilKit
import UIKit
@testable import PresentationCoreKit
@testable import PresentationUIKit

/// Mock des Fortschritt-Service — liefert einen gestubbten Status und
/// protokolliert die uebergebenen Eingaben.
final class MockAgendaProgressService: AgendaProgressServiceProtocol {

    var stubbedStatus: AgendaStatus?
    private(set) var statusCalled = false
    private(set) var lastNow: Date?

    func status(items: [AgendaItem], slotIntervals: [DateInterval], now: Date) -> AgendaStatus? {
        statusCalled = true
        lastNow = now
        return stubbedStatus
    }
}

/// Store mit eigener Wiederaufnahme: nennt eine Startseite und protokolliert
/// die gemeldeten Seiten. Alles Uebrige uebernimmt der Transient-Store.
final class ResumingPageStore: PresentationPageStore {

    private let base = TransientPresentationStore()
    var resumePageID: UUID?
    private(set) var reportedPageIDs: [UUID] = []

    init(resumePageID: UUID? = nil) {
        self.resumePageID = resumePageID
    }

    var isPersistent: Bool { true }

    func makeWhiteboardPage(order: Int) -> any PresentationPage {
        base.makeWhiteboardPage(order: order)
    }

    @discardableResult
    func makeImageElement(
        on page: any PresentationPage, imageData: Data, frame: CGRect, order: Int
    ) -> any PresentationPageImage {
        base.makeImageElement(on: page, imageData: imageData, frame: frame, order: order)
    }

    func deleteImageElement(_ element: any PresentationPageImage, on page: any PresentationPage) {
        base.deleteImageElement(element, on: page)
    }

    func imageElements(on page: any PresentationPage) -> [any PresentationPageImage] {
        base.imageElements(on: page)
    }

    func pageDidBecomeCurrent(_ page: any PresentationPage) {
        reportedPageIDs.append(page.id)
    }
}

@Suite("PresentationViewModel Tests")
@MainActor
struct PresentationViewModelTests {

    // MARK: - Hilfsfunktionen

    /// Erzeugt fluechtige Seiten mit gegebener Reihenfolge.
    private static func pages(_ orders: [Int], whiteboard: Bool = false) -> [TransientPresentationPage] {
        orders.map { TransientPresentationPage(order: $0, isWhiteboard: whiteboard) }
    }

    /// Programmatische PKDrawing mit einem Strich (Pencil-Striche sind in
    /// UI-Tests nicht simulierbar – Zeichnungslogik gehoert in Unit-Tests).
    private static func sampleDrawing() -> PKDrawing {
        let points = [CGPoint(x: 10, y: 10), CGPoint(x: 60, y: 40), CGPoint(x: 120, y: 80)].map {
            PKStrokePoint(location: $0, timeOffset: 0, size: CGSize(width: 4, height: 4),
                          opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        let path = PKStrokePath(controlPoints: points, creationDate: .now)
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .red), path: path)])
    }

    private func makeSut(
        pages: [TransientPresentationPage],
        store: PresentationPageStore = TransientPresentationStore(),
        attachmentResolver: ((String) -> MediaTarget?)? = nil
    ) -> PresentationViewModel {
        let sut = PresentationViewModel(
            pages: pages,
            store: store,
            attachmentResolver: attachmentResolver,
            saveDelay: .zero
        )
        // Wie die Ansicht beim ersten Erscheinen: erste Seite laden.
        sut.start()
        return sut
    }

    /// Kleines, echtes PNG – Grundlage fuer die Thumbnail-Erzeugung via ImageIO.
    private static func samplePNG(width: CGFloat = 800, height: CGFloat = 600) -> Data {
        let size = CGSize(width: width, height: height)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            UIColor.systemBlue.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        return image.pngData() ?? Data()
    }

    // MARK: - Agenda & Seitenkontext

    private static func contextData(title: String) -> Data? {
        PageContext(id: UUID(), title: title, detail: "B", form: "Plenum").encoded()
    }

    @Test("currentPageContext greift bei kontextlosen Seiten auf die vorige zurueck")
    func currentPageContext_carriesBackOverWhiteboards() {
        let pages = Self.pages([0, 1, 2, 3])
        pages[1].contextData = Self.contextData(title: "Einstieg")
        pages[3].contextData = Self.contextData(title: "Erarbeitung")
        let sut = makeSut(pages: pages)

        // Uebersichtsseite ohne Kontext.
        #expect(sut.currentPageContext == nil)
        sut.showNextPage()
        #expect(sut.currentPageContext?.title == "Einstieg")
        // Seite 2 (z. B. Whiteboard) ohne eigenen Kontext → Rueckgriff.
        sut.showNextPage()
        #expect(sut.currentPageContext?.title == "Einstieg")
        sut.showNextPage()
        #expect(sut.currentPageContext?.title == "Erarbeitung")
    }

    @Test("Ohne Agenda-Eingabe gibt es keinen Soll-Status")
    func hasAgenda_withoutInputFalse() {
        let sut = makeSut(pages: Self.pages([0]))

        #expect(!sut.hasAgenda)
        #expect(sut.agendaStatus(now: .now) == nil)
    }

    @Test("Mit Agenda-Eingabe delegiert der Soll-Status an den Service")
    func agendaStatus_delegatesToService() {
        let mock = MockAgendaProgressService()
        let item = AgendaItem(id: UUID(), title: "Einstieg", detail: nil, form: "Plenum",
                              durationMinutes: 45, materialTitles: [])
        let start = Date(timeIntervalSince1970: 1_755_000_000)
        let sut = PresentationViewModel(
            pages: Self.pages([0]),
            store: TransientPresentationStore(),
            agendaInput: (items: [item], slotIntervals: [DateInterval(start: start, duration: 2700)]),
            saveDelay: .zero,
            progressService: mock
        )
        let now = start.addingTimeInterval(60)

        #expect(sut.hasAgenda)
        _ = sut.agendaStatus(now: now)
        #expect(mock.statusCalled)
        #expect(mock.lastNow == now)
    }

    // MARK: - Navigation

    @Test("Init sortiert die Seiten nach Reihenfolge")
    func init_sortsPagesByOrder() {
        let unsorted = Self.pages([2, 0, 1])
        let sut = makeSut(pages: unsorted)

        #expect(sut.pages.map { $0.order } == [0, 1, 2])
        #expect(sut.currentIndex == 0)
        #expect(sut.pageLabel == "1/3")
    }

    @Test("Init laedt die erste Seite nicht, erst start() — und nur einmal")
    func start_loadsFirstPageOnceAndInitDoesNot() {
        let pages = [TransientPresentationPage(order: 0, baseImageData: Self.samplePNG()),
                     TransientPresentationPage(order: 1)]
        pages[0].drawingData = Self.sampleDrawing().dataRepresentation()
        let sut = PresentationViewModel(pages: pages, store: TransientPresentationStore(), saveDelay: .zero)

        // Nach init: nichts gelesen.
        #expect(!sut.hasLoadedPage)
        #expect(sut.currentBaseImage == nil)
        #expect(sut.currentDrawing.strokes.isEmpty)
        #expect(sut.drawingVersion == 0)

        sut.start()
        #expect(sut.hasLoadedPage)
        #expect(sut.currentBaseImage != nil)
        #expect(sut.currentDrawing.strokes.count == 1)
        let version = sut.drawingVersion

        // Erneutes Erscheinen der Ansicht laedt nicht nochmals.
        sut.start()
        #expect(sut.drawingVersion == version)
    }

    @Test("start() nach einem Seitenwechsel springt nicht auf die erste Seite zurueck")
    func start_afterPageChange_keepsCurrentPage() {
        let sut = makeSut(pages: Self.pages([0, 1]))
        sut.showNextPage()
        let version = sut.drawingVersion

        sut.start()

        #expect(sut.currentIndex == 1)
        #expect(sut.drawingVersion == version)
    }

    @Test("Navigation respektiert die Seitengrenzen")
    func navigation_respectsBounds() {
        let sut = makeSut(pages: Self.pages([0, 1]))

        #expect(!sut.canGoBack)
        sut.showPreviousPage()
        #expect(sut.currentIndex == 0)

        sut.showNextPage()
        #expect(sut.currentIndex == 1)
        #expect(!sut.canGoForward)
        sut.showNextPage()
        #expect(sut.currentIndex == 1)
    }

    @Test("Seitenwechsel speichert die Zeichnung der vorherigen Seite")
    func pageChange_savesPreviousDrawing() {
        let pages = Self.pages([0, 1])
        let sut = makeSut(pages: pages)

        sut.updateDrawing(Self.sampleDrawing(), version: sut.drawingVersion)
        sut.showNextPage()

        #expect(!pages[0].drawingData.isEmpty)
        let loaded = try? PKDrawing(data: pages[0].drawingData)
        #expect(loaded?.strokes.count == 1)
        // Auf der neuen Seite ist die Live-Zeichnung leer.
        #expect(sut.currentDrawing.strokes.isEmpty)
    }

    @Test("Seitenwechsel laedt die gespeicherte Zeichnung der neuen Seite")
    func pageChange_loadsNewPagesDrawing() {
        let pages = Self.pages([0, 1])
        pages[1].drawingData = Self.sampleDrawing().dataRepresentation()
        let sut = makeSut(pages: pages)

        sut.showNextPage()

        #expect(sut.currentDrawing.strokes.count == 1)
    }

    @Test("Annotationen bleiben je Seite getrennt und werden beim Zurueckblaettern wiederhergestellt")
    func backAndForth_keepsAnnotationsPerPage() {
        let pages = Self.pages([0, 1, 2])
        let sut = makeSut(pages: pages)

        // Seite 1: ein Strich, Seite 2: zwei Striche, Seite 3: bleibt leer.
        sut.updateDrawing(Self.sampleDrawing(), version: sut.drawingVersion)
        sut.showNextPage()
        let twoStrokes = PKDrawing(strokes: Self.sampleDrawing().strokes + Self.sampleDrawing().strokes)
        sut.updateDrawing(twoStrokes, version: sut.drawingVersion)
        sut.showNextPage()
        #expect(sut.currentDrawing.strokes.isEmpty)

        // Zurueckblaettern stellt die jeweilige Seiten-Zeichnung wieder her.
        sut.showPreviousPage()
        #expect(sut.currentDrawing.strokes.count == 2)
        sut.showPreviousPage()
        #expect(sut.currentDrawing.strokes.count == 1)

        // Und die Persistenz je Seite ist getrennt.
        #expect((try? PKDrawing(data: pages[0].drawingData))?.strokes.count == 1)
        #expect((try? PKDrawing(data: pages[1].drawingData))?.strokes.count == 2)
        #expect(pages[2].drawingData.isEmpty || (try? PKDrawing(data: pages[2].drawingData))?.strokes.count == 0)
    }

    // MARK: - Wiederaufnahme (resumePageID, pageDidBecomeCurrent)

    @Test("start() beginnt auf der vom Store genannten Seite und laedt deren Inhalt")
    func start_withResumePage_startsThere() {
        let pages = Self.pages([0, 1, 2])
        pages[2].drawingData = Self.sampleDrawing().dataRepresentation()
        let store = ResumingPageStore(resumePageID: pages[2].id)
        let sut = PresentationViewModel(pages: pages, store: store, saveDelay: .zero)

        // Der Initialisierer wertet die gemerkte Seite nicht aus (nichts laden).
        #expect(sut.currentIndex == 0)
        #expect(store.reportedPageIDs.isEmpty)

        sut.start()

        #expect(sut.currentIndex == 2)
        #expect(sut.currentDrawing.strokes.count == 1)
        // Genau ein Ladevorgang — Seite 1 wird nicht vorher geladen oder gemeldet.
        #expect(sut.drawingVersion == 1)
        #expect(store.reportedPageIDs == [pages[2].id])
    }

    @Test("Unbekannte gemerkte Seite: Start auf der ersten Seite")
    func start_withUnknownResumePage_startsOnFirstPage() {
        let pages = Self.pages([0, 1])
        let store = ResumingPageStore(resumePageID: UUID())
        let sut = makeSut(pages: pages, store: store)

        #expect(sut.currentIndex == 0)
        #expect(store.reportedPageIDs == [pages[0].id])
    }

    @Test("Store ohne eigene Implementierung beginnt auf der ersten Seite")
    func start_withDefaultStore_startsOnFirstPage() {
        let store: PresentationPageStore = TransientPresentationStore()
        let sut = makeSut(pages: Self.pages([0, 1]), store: store)
        sut.showNextPage()

        #expect(store.resumePageID == nil)
        #expect(sut.currentIndex == 1)
        // Neue Sitzung mit demselben Store: nichts gemerkt.
        #expect(makeSut(pages: Self.pages([0, 1]), store: store).currentIndex == 0)
    }

    @Test("Start, Blaettern, Sprung und Whiteboard melden die neue Seite sofort")
    func pageChanges_areReportedImmediately() throws {
        let pages = Self.pages([0, 1, 2, 3])
        let store = ResumingPageStore()
        let sut = makeSut(pages: pages, store: store)
        #expect(store.reportedPageIDs == [pages[0].id])

        sut.showNextPage()
        #expect(store.reportedPageIDs.last == pages[1].id)
        sut.jump(to: 3)
        #expect(store.reportedPageIDs.last == pages[3].id)
        sut.showPreviousPage()
        #expect(store.reportedPageIDs.last == pages[2].id)
        sut.insertWhiteboardPage()
        let whiteboard = try #require(sut.currentPage)
        #expect(whiteboard.isWhiteboard)
        #expect(store.reportedPageIDs.last == whiteboard.id)
        #expect(store.reportedPageIDs.count == 5)

        // Wirkungslose Navigation und das Beenden melden nichts.
        sut.jump(to: sut.currentIndex)
        sut.jump(to: 99)
        sut.end()
        #expect(store.reportedPageIDs.count == 5)
    }

    @Test("Zweites start() springt nicht auf die gemerkte Seite zurueck")
    func start_again_keepsCurrentPage() {
        let pages = Self.pages([0, 1, 2])
        let store = ResumingPageStore(resumePageID: pages[2].id)
        let sut = makeSut(pages: pages, store: store)
        sut.showPreviousPage()

        sut.start()

        #expect(sut.currentIndex == 1)
        #expect(store.reportedPageIDs == [pages[2].id, pages[1].id])
    }

    @Test("Seitenwechsel vor start() gewinnt gegen die gemerkte Seite")
    func start_afterEarlyPageChange_ignoresResumePage() {
        let pages = Self.pages([0, 1, 2])
        let store = ResumingPageStore(resumePageID: pages[2].id)
        let sut = PresentationViewModel(pages: pages, store: store, saveDelay: .zero)
        sut.showNextPage()

        sut.start()

        #expect(sut.currentIndex == 1)
        #expect(store.reportedPageIDs == [pages[1].id])
    }

    // MARK: - Direktsprung (Seitenleiste und Grid)

    @Test("jump wechselt auf einen gueltigen Index")
    func jump_validIndex_moves() {
        let sut = makeSut(pages: Self.pages([0, 1, 2, 3]))

        sut.jump(to: 3)

        #expect(sut.currentIndex == 3)
        #expect(sut.pageLabel == "4/4")
    }

    @Test("jump ignoriert ungueltige Indizes und die aktuelle Seite")
    func jump_invalidIndex_stays() {
        let sut = makeSut(pages: Self.pages([0, 1, 2]))
        sut.jump(to: 1)

        sut.jump(to: -1)
        #expect(sut.currentIndex == 1)

        sut.jump(to: 3)
        #expect(sut.currentIndex == 1)

        sut.jump(to: 1)
        #expect(sut.currentIndex == 1)
    }

    @Test("jump speichert die Zeichnung der verlassenen Seite")
    func jump_savesPreviousDrawing() {
        let pages = Self.pages([0, 1, 2])
        let sut = makeSut(pages: pages)

        sut.updateDrawing(Self.sampleDrawing(), version: sut.drawingVersion)
        sut.jump(to: 2)

        #expect(!pages[0].drawingData.isEmpty)
        #expect((try? PKDrawing(data: pages[0].drawingData))?.strokes.count == 1)
        #expect(sut.currentDrawing.strokes.isEmpty)
    }

    // MARK: - Thumbnails

    @Test("Thumbnail wird einmalig erzeugt und gecacht")
    func thumbnail_isCreatedAndCached() async {
        let sut = makeSut(pages: [TransientPresentationPage(order: 0, baseImageData: Self.samplePNG())])

        let page = sut.pages[0]
        #expect(sut.thumbnails.isEmpty)
        await sut.loadThumbnailIfNeeded(for: page)

        let first = sut.thumbnails[page.id]
        #expect(first != nil)
        // Downgesampelt: deutlich kleiner als das Original (800 pt breit).
        #expect((first?.size.width ?? .infinity) <= PresentationViewModel.thumbnailWidth * 2)

        // Zweiter Aufruf liefert dieselbe Instanz aus dem Cache.
        await sut.loadThumbnailIfNeeded(for: page)
        #expect(sut.thumbnails[page.id] === first)
    }

    @Test("Whiteboard- und bildlose Seiten erzeugen kein Thumbnail")
    func thumbnail_whiteboardWithoutDecoding() async {
        let whiteboard = TransientPresentationPage(order: 0, isWhiteboard: true)
        let withoutImage = TransientPresentationPage(order: 1)
        let sut = makeSut(pages: [whiteboard, withoutImage])

        await sut.loadThumbnailIfNeeded(for: whiteboard)
        await sut.loadThumbnailIfNeeded(for: withoutImage)

        #expect(sut.thumbnails.isEmpty)
    }

    @Test("Whiteboard-Einfuegen invalidiert die Kachel der neuen Seite")
    func thumbnail_invalidationOnWhiteboardInsertion() async throws {
        let page = TransientPresentationPage(order: 0, baseImageData: Self.samplePNG())
        let sut = makeSut(pages: [page])
        await sut.loadThumbnailIfNeeded(for: page)
        #expect(sut.thumbnails.count == 1)

        sut.insertWhiteboardPage()

        // Die neue Seite hat keine Kachel im Cache, die alte bleibt erhalten.
        let newPage = try #require(sut.currentPage)
        #expect(newPage.isWhiteboard)
        #expect(sut.thumbnails[newPage.id] == nil)
        #expect(sut.thumbnails[page.id] != nil)
    }

    @Test("Stift-Badge folgt dem Live-Zustand der aktuellen Seite")
    func hasAnnotations_reflectsLiveState() {
        let pages = Self.pages([0, 1])
        pages[1].drawingData = Self.sampleDrawing().dataRepresentation()
        let sut = makeSut(pages: pages)

        #expect(!sut.hasAnnotations(pages[0]))
        #expect(sut.hasAnnotations(pages[1]))

        // Noch ungespeicherte Striche der aktuellen Seite zaehlen bereits.
        sut.updateDrawing(Self.sampleDrawing(), version: sut.drawingVersion)
        #expect(sut.hasAnnotations(pages[0]))
    }

    // MARK: - Laserpointer

    @Test("Laserpointer meldet Positionen nur im aktiven Modus")
    func laserPointer_onlyWhileActive() {
        let sut = makeSut(pages: Self.pages([0]))

        sut.updateLaserPointer(CGPoint(x: 10, y: 20))
        #expect(sut.laserPointerPosition == nil)

        sut.setLaserPointer(active: true)
        sut.updateLaserPointer(CGPoint(x: 10, y: 20))
        #expect(sut.laserPointerPosition == CGPoint(x: 10, y: 20))

        // Loslassen blendet den Punkt aus.
        sut.updateLaserPointer(nil)
        #expect(sut.laserPointerPosition == nil)
    }

    @Test("Deaktivieren des Laserpointers loescht die Position")
    func laserPointer_deactivation_clearsPosition() {
        let sut = makeSut(pages: Self.pages([0]))
        sut.setLaserPointer(active: true)
        sut.updateLaserPointer(CGPoint(x: 5, y: 5))

        sut.setLaserPointer(active: false)

        #expect(sut.laserPointerPosition == nil)
        #expect(!sut.isLaserPointerActive)
    }

    // MARK: - Freeze und Blackout

    @Test("Einfrieren legt einen Snapshot an und gibt ihn beim Freigeben frei")
    func freeze_createsSnapshot() {
        let sut = makeSut(pages: [TransientPresentationPage(order: 0, baseImageData: Self.samplePNG())])
        #expect(sut.freezeSnapshot == nil)

        sut.setFrozen(true)
        #expect(sut.isFrozen)
        #expect(sut.freezeSnapshot != nil)

        sut.setFrozen(false)
        #expect(!sut.isFrozen)
        #expect(sut.freezeSnapshot == nil)
    }

    @Test("Blackout und Freeze koennen gleichzeitig aktiv sein; Vorrang klaert die Anzeige")
    func blackout_andFreeze_sideBySide() {
        let sut = makeSut(pages: Self.pages([0]))

        sut.setFrozen(true)
        sut.setBlackout(true)

        #expect(sut.isFrozen)
        #expect(sut.isBlackout)
        #expect(sut.freezeSnapshot != nil)
    }

    @Test("Trennen des externen Displays setzt Freeze und Blackout zurueck")
    func externalDisplay_disconnect_resetsStates() {
        let sut = makeSut(pages: Self.pages([0]))
        sut.reportExternalDisplay(connected: true)
        sut.setFrozen(true)
        sut.setBlackout(true)

        sut.reportExternalDisplay(connected: false)

        #expect(!sut.isExternalDisplayConnected)
        #expect(!sut.isFrozen)
        #expect(!sut.isBlackout)
        #expect(sut.freezeSnapshot == nil)
    }

    @Test("Beenden raeumt Laserpointer, Beamer-Zustaende und Timer ab")
    func end_clearsTransientStates() {
        let sut = makeSut(pages: Self.pages([0]))
        sut.reportExternalDisplay(connected: true)
        sut.setLaserPointer(active: true)
        sut.setFrozen(true)
        sut.setBlackout(true)
        sut.sessionTimer.start(duration: 300)

        sut.end()

        #expect(!sut.isLaserPointerActive)
        #expect(!sut.isFrozen)
        #expect(!sut.isBlackout)
        #expect(!sut.sessionTimer.isActive)
    }

    // MARK: - Zeichnung

    @Test("Beenden speichert die aktuelle Zeichnung")
    func end_savesCurrentDrawing() {
        let pages = Self.pages([0])
        let sut = makeSut(pages: pages)

        sut.updateDrawing(Self.sampleDrawing(), version: sut.drawingVersion)
        sut.end()

        #expect(!pages[0].drawingData.isEmpty)
    }

    @Test("Blaettern ohne neuen Strich schreibt die Zeichnung der Seite nicht erneut")
    func pageChange_withoutChange_doesNotWriteDrawing() {
        let pages = Self.pages([0, 1])
        let sut = makeSut(pages: pages)
        // Stand, den ein Speichern ueberschreiben wuerde: bleibt er, wurde nicht geschrieben.
        let marker = Data([1, 2, 3])
        pages[0].drawingData = marker

        sut.showNextPage()

        #expect(pages[0].drawingData == marker)
    }

    @Test("Zuruecksetzen loescht nur die Annotationen der aktuellen Seite")
    func clear_resetsOnlyCurrentPage() {
        let pages = Self.pages([0, 1])
        pages[1].drawingData = Self.sampleDrawing().dataRepresentation()
        let sut = makeSut(pages: pages)
        sut.updateDrawing(Self.sampleDrawing(), version: sut.drawingVersion)
        let versionBefore = sut.drawingVersion

        sut.clearCurrentDrawing()

        // Live-Zustand und Persistenz der aktuellen Seite sind leer …
        #expect(sut.currentDrawing.strokes.isEmpty)
        #expect(pages[0].drawingData.isEmpty)
        // … der Canvas wird ueber die Version zum Uebernehmen gezwungen …
        #expect(sut.drawingVersion > versionBefore)
        // … und andere Seiten bleiben unberuehrt.
        #expect((try? PKDrawing(data: pages[1].drawingData))?.strokes.count == 1)

        // Auch nach Beenden (speichert leere Zeichnung) bleibt die Seite leer ladbar.
        sut.end()
        let loaded = try? PKDrawing(data: pages[0].drawingData)
        #expect(loaded == nil || loaded?.strokes.isEmpty == true)
    }

    // MARK: - Zuordnung der Canvas-Meldungen (Version)

    @Test("Meldung mit aktueller Version wird Live-Zeichnung")
    func updateDrawing_currentVersion_isAccepted() {
        let pages = Self.pages([0, 1])
        let sut = makeSut(pages: pages)

        sut.updateDrawing(Self.sampleDrawing(), version: sut.drawingVersion)

        #expect(sut.currentDrawing.strokes.count == 1)
        sut.saveCurrentDrawing()
        #expect((try? PKDrawing(data: pages[0].drawingData))?.strokes.count == 1)
    }

    @Test("Verspaetete Meldung nach Seitenwechsel landet auf der verlassenen Seite, nicht auf der neuen")
    func updateDrawing_lateReportAfterPageChange_goesToDepartedPage() {
        let pages = Self.pages([0, 1])
        let sut = makeSut(pages: pages)
        let versionOfFirstPage = sut.drawingVersion
        // Seite 1 traegt bereits einen Strich; der zweite kommt erst nach dem Blaettern an.
        sut.updateDrawing(Self.sampleDrawing(), version: versionOfFirstPage)
        sut.showNextPage()

        let twoStrokes = PKDrawing(strokes: Self.sampleDrawing().strokes + Self.sampleDrawing().strokes)
        sut.updateDrawing(twoStrokes, version: versionOfFirstPage)

        // Die neue Seite bleibt unberuehrt …
        #expect(sut.currentDrawing.strokes.isEmpty)
        sut.saveCurrentDrawing()
        let secondPage = try? PKDrawing(data: pages[1].drawingData)
        #expect(secondPage == nil || secondPage?.strokes.isEmpty == true)
        // … der verspaetete Strich gehoert der verlassenen Seite.
        #expect((try? PKDrawing(data: pages[0].drawingData))?.strokes.count == 2)
    }

    @Test("Meldungen zu noch aelteren Versionen werden verworfen")
    func updateDrawing_staleVersion_isDiscarded() {
        let pages = Self.pages([0, 1, 2])
        let sut = makeSut(pages: pages)
        let versionOfFirstPage = sut.drawingVersion
        sut.showNextPage()
        sut.showNextPage()

        sut.updateDrawing(Self.sampleDrawing(), version: versionOfFirstPage)

        #expect(sut.currentDrawing.strokes.isEmpty)
        for page in pages {
            let drawing = try? PKDrawing(data: page.drawingData)
            #expect(drawing == nil || drawing?.strokes.isEmpty == true)
        }
    }

    @Test("Verspaetete Meldung nach Zeichnung loeschen bringt nichts zurueck")
    func updateDrawing_lateReportAfterClear_isDiscarded() {
        let pages = Self.pages([0])
        let sut = makeSut(pages: pages)
        let versionBeforeClear = sut.drawingVersion
        sut.updateDrawing(Self.sampleDrawing(), version: versionBeforeClear)

        sut.clearCurrentDrawing()
        sut.updateDrawing(Self.sampleDrawing(), version: versionBeforeClear)

        #expect(sut.currentDrawing.strokes.isEmpty)
        #expect(pages[0].drawingData.isEmpty)
    }

    // MARK: - Zeichenflaeche (Neuaufbau, P2)

    @Test("Neu angemeldete Flaeche bekommt die aktuelle Live-Zeichnung samt Version")
    func attachDrawingSurface_providesCurrentDrawing() {
        let pages = Self.pages([0, 1])
        let sut = makeSut(pages: pages)
        let first = sut.attachDrawingSurface()
        sut.updateDrawing(Self.sampleDrawing(), version: first.version, surface: first.surface)

        // Moduswechsel: SwiftUI baut die Flaeche neu auf.
        let second = sut.attachDrawingSurface()

        #expect(second.surface != first.surface)
        #expect(second.version == sut.drawingVersion)
        #expect(second.drawing.strokes.count == 1)
    }

    @Test("Meldung einer abgeloesten Flaeche ueberschreibt die Zeichnung nicht, auch bei gleicher Version")
    func updateDrawing_fromReplacedSurface_isDiscarded() {
        let pages = Self.pages([0, 1])
        let sut = makeSut(pages: pages)
        let first = sut.attachDrawingSurface()
        sut.updateDrawing(Self.sampleDrawing(), version: first.version, surface: first.surface)
        let second = sut.attachDrawingSurface()

        // Die alte Flaeche meldet einen leeren Stand (leer gestartetes oder
        // veraltetes Canvas) — er darf nichts ueberschreiben.
        sut.updateDrawing(PKDrawing(), version: first.version, surface: first.surface)

        #expect(sut.currentDrawing.strokes.count == 1)
        sut.saveCurrentDrawing()
        #expect((try? PKDrawing(data: pages[0].drawingData))?.strokes.count == 1)

        // Die neue Flaeche schreibt weiter auf ihren Stand.
        let twoStrokes = PKDrawing(strokes: Self.sampleDrawing().strokes + Self.sampleDrawing().strokes)
        sut.updateDrawing(twoStrokes, version: second.version, surface: second.surface)
        #expect(sut.currentDrawing.strokes.count == 2)
    }

    @Test("Abgeloeste Flaeche kann auch die verlassene Seite nicht mehr veraendern")
    func updateDrawing_fromReplacedSurface_doesNotTouchDepartedPage() {
        let pages = Self.pages([0, 1])
        let sut = makeSut(pages: pages)
        let first = sut.attachDrawingSurface()
        sut.updateDrawing(Self.sampleDrawing(), version: first.version, surface: first.surface)
        sut.showNextPage()
        _ = sut.attachDrawingSurface()

        sut.updateDrawing(PKDrawing(), version: first.version, surface: first.surface)

        #expect((try? PKDrawing(data: pages[0].drawingData))?.strokes.count == 1)
    }

    @Test("Verspaetete Meldung der aktiven Flaeche landet weiter auf der verlassenen Seite (E2)")
    func updateDrawing_lateReportOfActiveSurface_goesToDepartedPage() {
        let pages = Self.pages([0, 1])
        let sut = makeSut(pages: pages)
        let lease = sut.attachDrawingSurface()
        sut.showNextPage()

        sut.updateDrawing(Self.sampleDrawing(), version: lease.version, surface: lease.surface)

        #expect(sut.currentDrawing.strokes.isEmpty)
        #expect((try? PKDrawing(data: pages[0].drawingData))?.strokes.count == 1)
    }

    // MARK: - Whiteboard

    @Test("Whiteboard-Seite wird hinter der aktuellen Seite eingefuegt, nachfolgende ruecken auf")
    func whiteboard_insertsAfterCurrentPage() {
        let sut = makeSut(pages: Self.pages([0, 1]))

        sut.insertWhiteboardPage()

        #expect(sut.pages.count == 3)
        #expect(sut.currentIndex == 1)
        #expect(sut.currentPage?.isWhiteboard == true)
        // Reihenfolge bleibt lueckenlos: alte Seite 1 ist aufgerueckt.
        #expect(sut.pages.map { $0.order } == [0, 1, 2])
    }

    // MARK: - Werkzeugpalette

    @Test("Palette ruht bei offener Seitenuebersicht und im Laserpointer-Modus", arguments: [
        (false, false, true),
        (true, false, false),
        (false, true, false),
        (true, true, false),
    ])
    func toolPicker_visibility(showsPageGrid: Bool, laserPointer: Bool, expected: Bool) {
        let sut = makeSut(pages: Self.pages([0, 1]))

        sut.showsPageGrid = showsPageGrid
        sut.setLaserPointer(active: laserPointer)

        #expect(sut.isToolPickerVisible == expected)
    }

    // MARK: - Bild-Elemente

    @Test("Bild einfuegen zentriert um den Punkt und waehlt das Element aus")
    func imageInsertion_centersAndSelects() async {
        let sut = makeSut(pages: Self.pages([0], whiteboard: true))

        let success = await sut.insertImageElement(
            data: Self.samplePNG(width: 800, height: 600),
            at: CGPoint(x: 500, y: 400)
        )

        #expect(success)
        #expect(sut.currentImageElements.count == 1)
        guard let element = sut.currentImageElements.first else { return }
        // 320 pt Standardbreite, Seitenverhaeltnis 4:3 des Quellbilds.
        #expect(element.frame == CGRect(x: 340, y: 280, width: 320, height: 240))
        #expect(sut.selectedImageElementID == element.id)
        #expect(sut.elementImages[element.id] != nil)
    }

    @Test("Bild einfuegen am Rand bleibt innerhalb der Seite")
    func imageInsertion_atEdgeStaysInside() async {
        let sut = makeSut(pages: Self.pages([0], whiteboard: true))

        _ = await sut.insertImageElement(data: Self.samplePNG(), at: .zero)

        let frame = sut.currentImageElements.first?.frame ?? .null
        #expect(frame.minX == 0)
        #expect(frame.minY == 0)
    }

    @Test("Ungueltige Daten werden abgewiesen")
    func imageInsertion_invalidData_false() async {
        let sut = makeSut(pages: Self.pages([0]))

        let success = await sut.insertImageElement(data: Data("kein bild".utf8), at: .zero)

        #expect(!success)
        #expect(sut.currentImageElements.isEmpty)
    }

    @Test("Transiente Bilder ueberleben den Seitenwechsel")
    func imageInsertion_survivesPageChange() async {
        let sut = makeSut(pages: Self.pages([0, 1]))

        _ = await sut.insertImageElement(data: Self.samplePNG(), at: CGPoint(x: 500, y: 400))
        sut.showNextPage()
        #expect(sut.currentImageElements.isEmpty)
        sut.showPreviousPage()

        #expect(sut.currentImageElements.count == 1)
        // Nach dem Seitenwechsel ist nichts mehr ausgewaehlt.
        #expect(sut.selectedImageElementID == nil)
    }

    @Test("Live-Rahmen gilt nur bis zur Uebernahme ins Modell")
    func liveFrame_commitsOnlyAtGestureEnd() async {
        let sut = makeSut(pages: Self.pages([0], whiteboard: true))
        _ = await sut.insertImageElement(data: Self.samplePNG(), at: CGPoint(x: 500, y: 400))
        guard let element = sut.currentImageElements.first else { return }
        let oldFrame = element.frame

        sut.setLiveImageFrame(oldFrame.offsetBy(dx: 100, dy: 50))

        // Anzeige folgt dem Live-Rahmen, das Modell noch nicht.
        #expect(sut.frame(for: element) == oldFrame.offsetBy(dx: 100, dy: 50))
        #expect(element.frame == oldFrame)

        sut.commitLiveImageFrame()

        #expect(element.frame == oldFrame.offsetBy(dx: 100, dy: 50))
        #expect(sut.liveImageFrame == nil)
    }

    @Test("Live-Rahmen wird auf Mindestgroesse und sichtbare Lage begrenzt")
    func liveFrame_isBounded() async {
        let sut = makeSut(pages: Self.pages([0], whiteboard: true))
        _ = await sut.insertImageElement(data: Self.samplePNG(), at: CGPoint(x: 500, y: 400))

        // Kleiner als die Mindestkante und weit ausserhalb der Seite.
        sut.setLiveImageFrame(CGRect(x: -5000, y: -5000, width: 10, height: 10))
        sut.commitLiveImageFrame()

        guard let element = sut.currentImageElements.first else { return }
        #expect(element.frame.width == 80)
        // Mindestens 80 pt bleiben sichtbar.
        #expect(element.frame.minX >= 80 - element.frame.width)
        #expect(element.frame.minY >= 80 - element.frame.height)
    }

    @Test("Loeschen entfernt Element, Bildcache und Auswahl")
    func imageDeletion_removesElementAndSelection() async {
        let sut = makeSut(pages: Self.pages([0], whiteboard: true))
        _ = await sut.insertImageElement(data: Self.samplePNG(), at: CGPoint(x: 500, y: 400))
        guard let id = sut.selectedImageElementID else { return }

        sut.deleteSelectedImageElement()

        #expect(sut.currentImageElements.isEmpty)
        #expect(sut.elementImages[id] == nil)
        #expect(sut.selectedImageElementID == nil)
    }

    @Test("imageElement(at:) liefert das oberste Bild unter dem Punkt")
    func imageElementAtPoint_returnsTopmost() async {
        let sut = makeSut(pages: Self.pages([0], whiteboard: true))
        _ = await sut.insertImageElement(data: Self.samplePNG(), at: CGPoint(x: 500, y: 400))
        _ = await sut.insertImageElement(data: Self.samplePNG(), at: CGPoint(x: 500, y: 400))

        let hit = sut.imageElement(at: CGPoint(x: 500, y: 400))

        #expect(hit?.id == sut.currentImageElements.last?.id)
        #expect(sut.imageElement(at: CGPoint(x: 5, y: 700)) == nil)
    }

    @Test("Normalisierung verkleinert auf die Maximalkante")
    func normalization_shrinksToMaxEdge() async {
        let data = Self.samplePNG(width: 1200, height: 600)

        let result = await PresentationViewModel.normalizeImageData(data, maxEdge: 400)

        #expect(result != nil)
        #expect(result?.pixelSize.width ?? 0 <= 400)
        #expect(result?.pixelSize.height ?? 0 <= 400)
    }
}
