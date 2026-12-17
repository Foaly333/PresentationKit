//
//  PresentationView.swift
//  PresentationUIKit
//
//  Vollbild-Praesentationsansicht: Seitenbild + PencilKit-Canvas, Seitenleiste
//  und Grid-Overlay fuer den Direktsprung, Laserpointer, Arbeitsphasen-Timer,
//  Steuerleiste und Anbindung des externen Displays. Ohne Beamer laeuft die
//  Praesentation im Vollbild auf dem Geraet. Bei regulaerer Breite (iPad, Mac)
//  waehlt der Praesentator zusaetzlich die Ansichten Vorschau, Regie und — mit
//  `PresentationCompanion` — die Begleitspalte: die
//  aktuelle Folie bleibt dieselbe beschreibbare Seitenflaeche, daneben (im
//  Hochformat darunter) eine Nebenspalte. Zoom transformiert die gesamte
//  Seitenflaeche; alle Eingaben bleiben kanonisch.
//
//  Oeffentliches API des Pakets: Seiten + Store + optionale Agenda-Eingabe,
//  Anhang-Aufloesung, Konfiguration und Steuerleisten-Slot. Alles Weitere
//  (ViewModel, Overlays) bleibt paketintern.
//

import PhotosUI
import PresentationCoreKit
import SwiftUI
import PencilKit
import UniformTypeIdentifiers

public struct PresentationView: View {

    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var viewModel: PresentationViewModel
    @State private var externalDisplay = ExternalDisplayController()
    /// Ecke des eingeklappten Steuerleisten-Symbols; bleibt ueber
    /// Ein-/Ausklappen hinweg erhalten.
    @State private var collapsedToolbarCorner: ToolbarCorner = .bottomTrailing
    /// Gemessene Breite der Steuerleiste und der Timer-Kapsel; entscheiden,
    /// ob die Kapsel neben oder ueber der Leiste sitzt.
    @State private var toolbarWidth: CGFloat = 0
    @State private var timerCapsuleWidth: CGFloat = 0
    private let configuration: PresentationConfiguration
    private let toolbarAccessory: AnyView?

    // Aufgeloestes Medium bzw. Hinweis bei nicht aufloesbarer Referenz.
    @State private var presentedMedium: PresentedMedium?
    @State private var mediaHint = false

    // Bild-Einfuegen: Langdruck-Menue und Bildquellen.
    /// Position des offenen Einfuege-Menues (kanonischer Raum); nil = zu.
    @State private var imageMenuPoint: CGPoint?
    /// Einfuegeposition — bleibt ueber die Picker-Praesentation hinweg erhalten.
    @State private var imageInsertionPoint: CGPoint = .zero
    /// Bild-Element unter dem Langdruck (fuer Bearbeiten/Loeschen im Menue).
    @State private var hitImageID: UUID?
    /// Zwischenablage bietet ein Bild an (Stand beim Oeffnen des Menues).
    @State private var pasteboardHasImage = false
    @State private var showsPhotoPicker = false
    @State private var photoSelection: PhotosPickerItem?
    @State private var showsFilePicker = false
    @State private var imageError: String?

    /// Baut die Praesentation aus Seiten und Store. `agendaInput` speist den
    /// Soll-Chip, `attachmentResolver` loest Anhang-Referenzen der
    /// Medien-Elemente auf, `toolbarAccessory` haengt App-Chrome in die
    /// Steuerleiste (rechte Zone). `companion` liefert Begleitseiten je Seite
    /// fuer den Modus „Begleitspalte“ (nur auf dem Geraet, nie am Beamer);
    /// ohne Companion gibt es den Modus nicht.
    public init(
        pages: [any PresentationPage],
        store: PresentationPageStore,
        agendaInput: (items: [AgendaItem], slotIntervals: [DateInterval])? = nil,
        attachmentResolver: ((String) -> MediaTarget?)? = nil,
        companion: PresentationCompanion? = nil,
        configuration: PresentationConfiguration = PresentationConfiguration(),
        toolbarAccessory: AnyView? = nil
    ) {
        _viewModel = State(initialValue: PresentationViewModel(
            pages: pages,
            store: store,
            agendaInput: agendaInput,
            attachmentResolver: attachmentResolver,
            allowsPresenterLayouts: configuration.showsPresenterLayouts,
            companion: companion
        ))
        self.configuration = configuration
        self.toolbarAccessory = toolbarAccessory
    }

    public var body: some View {
        GeometryReader { geometry in
            let layout = viewModel.effectiveLayout(isRegularWidth: supportsPresenterLayouts)
            ZStack {
                Color.black.ignoresSafeArea()

                // Die Seitenflaeche entsteht erst, wenn `start()` die erste
                // Seite geladen hat — so baut das Canvas nicht zuerst eine
                // leere Zeichnung auf, die sofort ersetzt wird.
                if viewModel.hasLoadedPage {
                    presenterContent(in: geometry.size, layout: layout)
                }

                VStack {
                    HStack {
                        Spacer()
                        displayBadge
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 16)

                    Spacer()

                    if !viewModel.isToolbarCollapsed {
                        PresentationToolbar(
                            viewModel: viewModel,
                            configuration: configuration,
                            end: {
                                viewModel.end()
                                dismiss()
                            },
                            insertWhiteboard: {
                                viewModel.insertWhiteboardPage()
                            },
                            layout: layout,
                            showsLayoutMenu: allowsLayoutSwitching,
                            accessory: toolbarAccessory
                        )
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: {
                            toolbarWidth = $0
                        }
                        .modifier(TimerCapsulePlacement(
                            capsule: timerCapsule,
                            position: TimerCapsulePosition.position(
                                containerWidth: geometry.size.width,
                                toolbarWidth: toolbarWidth,
                                capsuleWidth: timerCapsuleWidth
                            )
                        ))
                        .padding(.bottom, 8)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    } else if let timerCapsule {
                        // Eingeklappte Leiste: die Kapsel bleibt unten in der
                        // Mitte sichtbar; der Ausklapp-Knopf sitzt in einer Ecke
                        // (`ToolbarCorner`) und wird nicht verdeckt.
                        timerCapsule
                            .padding(.bottom, 8)
                            .transition(.opacity)
                    }
                }

                sidebar

                if viewModel.isToolbarCollapsed {
                    CollapsedToolbarButton(
                        viewModel: viewModel,
                        corner: $collapsedToolbarCorner,
                        containerSize: geometry.size
                    ) {
                        viewModel.isToolbarCollapsed = false
                    }
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
                }

                if viewModel.showsPageGrid {
                    PageGridView(viewModel: viewModel) {
                        viewModel.showsPageGrid = false
                    }
                    .transition(.opacity)
                }

                // Quiz-Overlay (steuernd); der Beamer spiegelt den Zustand.
                if viewModel.activeQuiz != nil {
                    Color.black.opacity(0.35)
                        .ignoresSafeArea()
                        .onTapGesture { viewModel.closeQuiz() }
                    QuizOverlayView(viewModel: viewModel)
                        .transition(.scale(scale: 0.94).combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.2), value: viewModel.isSidebarVisible)
            .animation(.easeInOut(duration: 0.2), value: viewModel.showsPageContext)
            .animation(.easeInOut(duration: 0.2), value: viewModel.showsPageGrid)
            .animation(.spring(duration: 0.3), value: viewModel.isToolbarCollapsed)
            .animation(.easeInOut(duration: 0.2), value: viewModel.activeQuiz != nil)
            .animation(.easeInOut(duration: 0.25), value: layout)
        }
        .background {
            PresentationKeyboardShortcuts(
                viewModel: viewModel,
                allowsLayoutShortcuts: allowsLayoutSwitching
            )
        }
        .statusBarHidden()
        .sheet(item: $presentedMedium) { medium in
            switch medium.kind {
            case .attachment:
                QuickLookSheet(url: medium.url, title: medium.url.lastPathComponent)
            case .web:
                SafariSheet(url: medium.url)
            }
        }
        .alert(localized("Medium nicht auffindbar"), isPresented: $mediaHint) {
            Button("OK") {}
        } message: {
            Text(localized("Die referenzierte URL oder der Anhang konnte nicht aufgelöst werden."))
        }
        .photosPicker(isPresented: $showsPhotoPicker, selection: $photoSelection, matching: .images)
        .onChange(of: photoSelection) { _, selection in
            guard let selection else { return }
            Task {
                let data = try? await selection.loadTransferable(type: Data.self)
                photoSelection = nil
                await insertImage(data: data)
            }
        }
        .fileImporter(isPresented: $showsFilePicker, allowedContentTypes: [.image]) { result in
            guard case .success(let url) = result else { return }
            let data = readFile(url)
            Task { await insertImage(data: data) }
        }
        .alert(localized("Bild einfügen"), isPresented: .constant(imageError != nil)) {
            Button("OK") { imageError = nil }
        } message: {
            Text(imageError ?? "")
        }
        .background { externalDisplayAnchor }
        .onAppear {
            // Erst hier laden: `init` laeuft bei jeder Neuberechnung der
            // Elternansicht und darf nichts Teures tun (S15).
            viewModel.start()
            externalDisplay.start(viewModel: viewModel)
        }
        .onDisappear {
            viewModel.end()
            externalDisplay.end()
        }
    }

    // MARK: - Timer-Kapsel

    /// Kapsel des laufenden, pausierten oder abgelaufenen Timers; nil ohne
    /// aktiven Timer oder bei abgeschaltetem Timer.
    private var timerCapsule: TimerCapsuleSlot? {
        guard configuration.showsTimer, viewModel.sessionTimer.isActive else { return nil }
        return TimerCapsuleSlot(timer: viewModel.sessionTimer) { timerCapsuleWidth = $0 }
    }

    // MARK: - Beamer

    /// Ab iOS 27 registriert dieser unsichtbare Anker den Scene-Accessory fuer
    /// den Beamer (siehe `ExternalDisplayAccessory.swift`); unter iOS 26 leer.
    @ViewBuilder
    private var externalDisplayAnchor: some View {
        if #available(iOS 27, *) {
            ExternalDisplayAccessoryView(controller: externalDisplay)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    // MARK: - Medium

    /// Loest die Medien-Referenz auf und praesentiert QuickLook (Anhang) bzw.
    /// eine Safari-View (URL); nicht aufloesbar → Hinweis statt Crash.
    private func openMedia(_ element: InteractiveElement) {
        switch viewModel.mediaTarget(for: element) {
        case .url(let url):
            presentedMedium = PresentedMedium(url: url, kind: .web)
        case .attachment(let data, let filename):
            let target = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
            do {
                try data.write(to: target)
                presentedMedium = PresentedMedium(url: target, kind: .attachment)
            } catch {
                mediaHint = true
            }
        case nil:
            mediaHint = true
        }
    }

    // MARK: - Bild einfuegen

    /// Unsichtbarer 1-pt-Anker an der Langdruck-Position, umgerechnet vom
    /// kanonischen Raum in die aeusseren Koordinaten (die Seitenflaeche liegt
    /// zentriert, gezoomt und per `scaleEffect` skaliert — Popover-Anker
    /// muessen ausserhalb der Skalierung liegen). Das Einfuege-Menue erscheint
    /// als Popover genau am gedrueckten Punkt.
    private func imageMenuAnchor(in available: CGSize) -> some View {
        let canonical = viewModel.canonicalSize
        let scale = scaleFactor(for: canonical, in: available)
        let point = viewModel.pageZoom.framePoint(for: imageMenuPoint ?? .zero)
        return Color.clear
            .frame(width: 1, height: 1)
            .position(x: available.width / 2 + (point.x - canonical.width / 2) * scale,
                      y: available.height / 2 + (point.y - canonical.height / 2) * scale)
            .confirmationDialog(
                hitImageID == nil ? localized("Bild einfügen") : localized("Bild"),
                isPresented: Binding(
                    get: { imageMenuPoint != nil },
                    set: { if !$0 { imageMenuPoint = nil } }
                ),
                titleVisibility: .visible
            ) {
                imageMenuActions
            }
    }

    @ViewBuilder
    private var imageMenuActions: some View {
        if let hitID = hitImageID {
            Button(localized("Bild verschieben/skalieren")) {
                viewModel.selectImageElement(hitID)
            }
            Button(localized("Bild löschen"), role: .destructive) {
                viewModel.deleteImageElement(hitID)
            }
        }
        if pasteboardHasImage {
            Button(localized("Aus Zwischenablage einfügen")) { insertFromPasteboard() }
        }
        Button(localized("Aus Fotos einfügen")) { showsPhotoPicker = true }
        Button(localized("Aus Dateien einfügen")) { showsFilePicker = true }
    }

    private func insertFromPasteboard() {
        let pageID = viewModel.currentPage?.id
        Task {
            let data = await PasteboardImageReader.imageData(in: .general)
            // Zugesagte Daten koennen dauern: Der Punkt gehoert zur Seite des Menues.
            guard viewModel.currentPage?.id == pageID else { return }
            // Ohne Daten (Einsetzen abgelehnt, Zusage nicht eingeloest) meldet
            // `insertImage` den Fehlschlag; „kein Bild“ waere dann falsch.
            await insertImage(data: data)
        }
    }

    private func insertImage(data: Data?) async {
        guard let data,
              await viewModel.insertImageElement(data: data, at: imageInsertionPoint)
        else {
            imageError = localized("Die Auswahl konnte nicht als Bild eingefügt werden.")
            return
        }
    }

    /// Liest eine per Dateien-App gewaehlte Datei (Security-Scoped-Zugriff).
    private func readFile(_ url: URL) -> Data? {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        return try? Data(contentsOf: url)
    }

    // MARK: - Ansichtsmodi

    /// Vorschau und Regie nur bei regulaerer Breite und nicht auf dem iPhone
    /// (ein grosses iPhone meldet im Querformat ebenfalls regulaere Breite).
    private var supportsPresenterLayouts: Bool {
        horizontalSizeClass == .regular && UIDevice.current.userInterfaceIdiom != .phone
    }

    /// Umschalter und ⌘1–⌘4 erscheinen nur, wo die Modi auch wirken.
    private var allowsLayoutSwitching: Bool {
        configuration.showsPresenterLayouts && supportsPresenterLayouts
    }

    /// Vollbild: die Folie auf der ganzen Flaeche. Vorschau, Regie und
    /// Begleitspalte: Folie und Nebenspalte (Begleitspalte haelftig); unten bleibt Platz fuer Steuerleiste bzw.
    /// eingeklapptes Symbol, damit nichts die Spalte verdeckt.
    ///
    /// WICHTIG: Alle Modi teilen EINEN Aufbau — nur das Layout (`AnyLayout`)
    /// und die Nebenspalte wechseln. Die Folie bleibt so ueber jeden Modus-,
    /// Rotations- und Groessenwechsel dieselbe View-Identitaet: Canvas,
    /// ToolPicker (samt Lage der Palette) und First Responder entstehen nicht
    /// neu. Getrennte Zweige (`if` Vollbild / `else` Spalte) bauten die
    /// Zeichenflaeche bei jedem Wechsel von und zu Vollbild ab und neu auf.
    private func presenterContent(in size: CGSize, layout: PresenterLayout) -> some View {
        let isFullscreen = layout == .fullscreen
        let inset = isFullscreen ? 0 : PresenterLayoutMetrics.spacing
        let bottomInset = isFullscreen ? 0 : PresenterLayoutMetrics.toolbarReserve
        let metrics = PresenterLayoutMetrics(
            available: CGSize(
                width: size.width - 2 * inset,
                height: size.height - inset - bottomInset
            ),
            pageAspectRatio: viewModel.aspectRatio,
            isEvenSplit: layout == .companion
        )
        let stack = isFullscreen
            ? AnyLayout(ZStackLayout())
            : metrics.isColumnBeside
                ? AnyLayout(HStackLayout(spacing: PresenterLayoutMetrics.spacing))
                : AnyLayout(VStackLayout(spacing: PresenterLayoutMetrics.spacing))
        return stack {
            slideArea(in: isFullscreen ? size : metrics.slideSize, layout: layout)
            if !isFullscreen {
                sideColumn(layout: layout, isBelowSlide: !metrics.isColumnBeside)
                    .frame(width: metrics.columnSize.width, height: metrics.columnSize.height)
            }
        }
        .padding(.horizontal, inset)
        .padding(.top, inset)
        .padding(.bottom, bottomInset)
        .frame(width: size.width, height: size.height)
    }

    @ViewBuilder
    private func sideColumn(layout: PresenterLayout, isBelowSlide: Bool) -> some View {
        switch layout {
        case .preview:
            PreviewColumnView(viewModel: viewModel, isBelowSlide: isBelowSlide)
        case .director:
            DirectorColumnView(viewModel: viewModel)
        case .companion:
            CompanionColumnView(viewModel: viewModel)
        case .fullscreen:
            EmptyView()
        }
    }

    /// Bereich der aktuellen Folie samt der an sie gebundenen Einblendungen
    /// (Einfuege-Menue, Kontext-Karte).
    private func slideArea(in size: CGSize, layout: PresenterLayout) -> some View {
        ZStack {
            pageSurface(in: size)

            imageMenuAnchor(in: size)

            // Kein grosser Countdown auf dem Geraet (E17): die Restzeit zeigt
            // die Timer-Kapsel an der Steuerleiste, den Countdown nur der Beamer.

            // Kontext-Karte des aktuellen Materials, oben rechts unter dem
            // Beamer-Badge — reine Regieinfo auf dem Geraet. In der Regie steht
            // die Phase dauerhaft in der Spalte.
            if layout != .director, viewModel.showsPageContext,
               let context = viewModel.currentPageContext {
                VStack {
                    HStack {
                        Spacer()
                        PageContextOverlay(context: context) {
                            viewModel.showsPageContext = false
                        }
                    }
                    .padding(.trailing, 24)
                    .padding(.top, 64)
                    Spacer()
                }
                .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .contentShape(Rectangle())
    }

    // MARK: - Seite und Canvas

    /// Seite und Canvas werden IMMER in der kanonischen Groesse layoutet und nur
    /// zur Darstellung skaliert (aspect fit). Die Strichkoordinaten sind dadurch
    /// geraete- und rotationsunabhaengig – Annotationen bleiben pro Seite
    /// lagestabil. Auch der Laserpointer wird so kanonisch erfasst.
    ///
    /// Der Zoom transformiert die Ebenen gemeinsam innerhalb des kanonischen
    /// Rahmens (`PageZoomEffect`) und wird auf ihn beschnitten. Hit-Testing
    /// invertiert die Transformation — Striche, Laserpointer, Langdruck, Drop
    /// und Element-Taps bleiben kanonisch. Nur der Laserpointer-Punkt liegt
    /// ausserhalb, damit er beim Zoomen nicht mitwaechst.
    private func pageSurface(in available: CGSize) -> some View {
        let canonical = viewModel.canonicalSize
        let scale = scaleFactor(for: canonical, in: available)
        let zoom = viewModel.pageZoom
        return ZStack(alignment: .topLeading) {
            zoomedLayers
                .frame(width: canonical.width, height: canonical.height)
                .modifier(PageZoomEffect(zoom: zoom))
            if let point = viewModel.laserPointerPosition {
                LaserPointerDotView(position: zoom.framePoint(for: point))
            }
        }
        .frame(width: canonical.width, height: canonical.height)
        .clipped()
        .animation(.easeOut(duration: 0.15), value: viewModel.laserPointerPosition == nil)
        .scaleEffect(scale)
        .frame(width: canonical.width * scale, height: canonical.height * scale)
    }

    /// Alle Ebenen der Seite, die der Zoom gemeinsam transformiert.
    private var zoomedLayers: some View {
        ZStack {
            pageBackground
            // Eingefuegte Bilder unter dem Canvas: Striche liegen ueber ihnen.
            PageImagesLayer(viewModel: viewModel)
            PencilCanvasView(
                drawing: viewModel.currentDrawing,
                drawingVersion: viewModel.drawingVersion,
                canonicalSize: viewModel.canonicalSize,
                attachSurface: { viewModel.attachDrawingSurface() },
                onDrawingChanged: { viewModel.updateDrawing($0, version: $1, surface: $2) },
                onSwipeLeft: { viewModel.showNextPage() },
                onSwipeRight: { viewModel.showPreviousPage() },
                onLongPress: { point in
                    imageInsertionPoint = point
                    hitImageID = viewModel.imageElement(at: point)?.id
                    pasteboardHasImage = PasteboardImageReader.hasImage(in: .general)
                    imageMenuPoint = point
                },
                onImageDropped: { data, point in
                    imageInsertionPoint = point
                    Task { await insertImage(data: data) }
                },
                isLaserPointerActive: viewModel.isLaserPointerActive,
                isToolPickerVisible: viewModel.isToolPickerVisible,
                allowsImageInsertion: configuration.allowsImageInsertion,
                isZoomed: viewModel.pageZoom.isZoomed,
                onZoom: { viewModel.zoom(by: $0, around: $1) },
                onPanZoom: { viewModel.panZoom(by: $0) }
            )
            if viewModel.isLaserPointerActive {
                LaserPointerCapture { viewModel.updateLaserPointer($0) }
            }
            // Tap-Flaechen der interaktiven Elemente — im kanonischen Raum,
            // skaliert mit der Seite.
            InteractiveElementsOverlay(viewModel: viewModel, configuration: configuration) { element in
                openMedia(element)
            }
            // Bearbeitungsschicht des ausgewaehlten Bildes (nur bei Auswahl aktiv).
            if configuration.allowsImageInsertion {
                PageImageEditOverlay(viewModel: viewModel) {
                    viewModel.deleteSelectedImageElement()
                }
            }
        }
    }

    @ViewBuilder
    private var pageBackground: some View {
        if let image = viewModel.currentBaseImage {
            Image(uiImage: image)
                .resizable()
        } else {
            // Whiteboard oder fehlendes Bild: weisse Flaeche.
            Color.white
        }
    }

    /// Aspect-fit-Faktor, mit dem der kanonische Seitenraum in den verfuegbaren
    /// Platz skaliert wird.
    private func scaleFactor(for canonical: CGSize, in available: CGSize) -> CGFloat {
        guard available.width > 0, available.height > 0,
              canonical.width > 0, canonical.height > 0 else { return 1 }
        return min(available.width / canonical.width, available.height / canonical.height)
    }

    // MARK: - Seitenleiste und Badge

    @ViewBuilder
    private var sidebar: some View {
        if viewModel.isSidebarVisible {
            HStack(spacing: 0) {
                PageSidebarView(viewModel: viewModel)
                Spacer(minLength: 0)
            }
            .transition(.move(edge: .leading))
        }
    }

    /// Auf dem Geraet bleibt immer das Live-Bild sichtbar – ein aktiver
    /// Beamer-Zustand wird darum nur als Badge angezeigt.
    @ViewBuilder
    private var displayBadge: some View {
        if viewModel.isBlackout || viewModel.isFrozen {
            Label(viewModel.isBlackout ? localized("Beamer schwarz") : localized("Beamer eingefroren"),
                  systemImage: viewModel.isBlackout ? "rectangle.slash" : "pause.rectangle")
                .font(.footnote.weight(.semibold))
                .labelStyle(.titleAndIcon)
                .foregroundStyle(.black)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.orange, in: Capsule())
                .accessibilityIdentifier("praesentation.beamer.badge")
        }
    }
}
