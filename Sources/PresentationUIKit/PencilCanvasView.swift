//
//  PencilCanvasView.swift
//  PresentationUIKit
//
//  `PKCanvasView`-Wrapper mit `PKToolPicker` und Swipe-Gesten fuer die
//  Seitennavigation. Die Eingabepolitik folgt der Systemeinstellung „Nur mit
//  Apple Pencil zeichnen" (`drawingPolicy = .default`): zeichnen Finger nicht,
//  blaettern sie stattdessen per Ein-Finger-Swipe. Der Zwei-Finger-Swipe bleibt
//  in beiden Faellen als verlaesslicher Weg erhalten.
//
//  Zoom: Pinch (auch Trackpad) zoomt, Zwei-Finger-Ziehen (auch Trackpad-
//  Scrollen) verschiebt den Ausschnitt. Solange gezoomt ist, ruht jedes
//  Blaettern per Wischgeste — auch der Ein-Finger-Swipe im Pencil-only-
//  Betrieb, damit ein Handballen beim Schreiben im Zoom nicht weiterblaettert
//  und den Zoom verwirft. Verschoben wird darum bewusst nur mit zwei Fingern.
//

import SwiftUI
import PencilKit
import UniformTypeIdentifiers

/// `PKCanvasView`, das PencilKits eigenes Edit-Menue („Alles auswaehlen“ /
/// „Leerzeile einfuegen“) dauerhaft unterbindet — der Rechtsklick gehoert dem
/// Bild-Einfuege-Menue; damit entfaellt bewusst auch das Kontextmenue der
/// Lasso-Auswahl. PencilKit haengt die Menue-Interaktion NICHT (nur) an das
/// Canvas selbst, sondern an interne Subviews und legt sie auch nachtraeglich
/// wieder an — einmaliges Entfernen am Canvas genuegte deshalb nicht. Der
/// `addInteraction`-Override sperrt das Canvas selbst, `layoutSubviews`
/// raeumt den gesamten Subview-Baum bei jedem Layout-Durchlauf.
final class MenuSuppressingCanvasView: PKCanvasView {
    /// Version der Zeichnung, die dieses Canvas zeigt. Jede Version bekommt ein
    /// eigenes Canvas (siehe `PencilCanvasView`); Meldungen tragen sie mit, damit
    /// das ViewModel sie der richtigen Seite zuschreibt.
    var drawingVersion = 0
    /// Ein-Finger-Swipes; werden je nach Eingabepolitik ein-/ausgeschaltet.
    var oneFingerRecognizers: [UISwipeGestureRecognizer] = []
    /// Zwei-Finger-Swipes; ruhen, solange gezoomt ist.
    var twoFingerRecognizers: [UISwipeGestureRecognizer] = []

    /// Eigener Undo-Verlauf je Canvas. Ohne ihn liefert `undoManager` den
    /// gemeinsamen Verlauf der Responder-Kette (Fenster bzw. Hosting): Die
    /// Undo-Schritte eines abgeloesten Canvas blieben dort stehen, und die
    /// Rueckgaengig-Taste des ToolPickers veraenderte das unsichtbare alte
    /// Canvas — dessen Meldung landete als „verspaeteter Strich“ (E2) auf
    /// der verlassenen Seite. PencilKit registriert seine Schritte ueber
    /// `undoManager` des Canvas (die internen Subviews fragen ueber die
    /// Responder-Kette hier an), der ToolPicker und ⌘Z fragen den First
    /// Responder — beides trifft jetzt diesen Verlauf, der mit dem Canvas endet.
    private let canvasUndoManager = UndoManager()

    override var undoManager: UndoManager? { canvasUndoManager }

    /// Abgeloest: Undo-Verlauf leeren und keine Schritte mehr aufnehmen. Danach
    /// kann nur noch eine verspaetete Meldung des echten letzten Strichs
    /// eintreffen (E2), kein Rueckgaengig/Wiederholen.
    func retire() {
        canvasUndoManager.removeAllActions()
        if canvasUndoManager.isUndoRegistrationEnabled {
            canvasUndoManager.disableUndoRegistration()
        }
    }

    override func addInteraction(_ interaction: UIInteraction) {
        guard !(interaction is UIEditMenuInteraction) else { return }
        super.addInteraction(interaction)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        Self.removeSystemMenus(in: self)
    }

    /// Entfernt Edit- und Kontextmenue-Interaktionen aus allen Subviews
    /// (nicht vom Canvas selbst — dort liegt auf dem Mac unsere eigene
    /// `UIContextMenuInteraction` fuer das Einfuege-Menue).
    private static func removeSystemMenus(in view: UIView) {
        for subview in view.subviews {
            for interaction in subview.interactions
            where interaction is UIEditMenuInteraction || interaction is UIContextMenuInteraction {
                subview.removeInteraction(interaction)
            }
            removeSystemMenus(in: subview)
        }
    }
}

/// Container der Zeichenflaeche: haelt das sichtbare Canvas in der
/// kanonischen Groesse der aktuellen Seite (`canvasSize`, vom Coordinator
/// gesetzt). Bewusst NICHT aus `bounds`: Beim Seitenwechsel traegt der
/// Container bis zum naechsten SwiftUI-Layout noch die Masse der vorigen
/// Seite, und ein PKCanvasView, das zwischen zwei Groessen hin- und
/// hergesetzt wird, zeigt Striche nicht mehr verlaesslich an (P6). Kein
/// Autoresizing — das rechnete aus einem noch leeren Container falsch hoch.
final class CanvasContainerView: UIView {
    /// Rahmengroesse des aktiven Canvas (kanonische Seitengroesse).
    var canvasSize: CGSize = .zero {
        didSet { if canvasSize != oldValue { setNeedsLayout() } }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard canvasSize.width > 0, canvasSize.height > 0 else { return }
        let frame = CGRect(origin: .zero, size: canvasSize)
        for subview in subviews where !subview.isHidden && subview.frame != frame {
            subview.frame = frame
        }
    }
}

/// Zeichenflaeche der Praesentation.
///
/// WICHTIG: Jede neue Zeichnungsversion (Seitenwechsel, Whiteboard einfuegen,
/// Zeichnung loeschen) bekommt ein FRISCHES `PKCanvasView`. Ein langlebiges
/// Canvas, dem nur `drawing` neu zugewiesen wird, trug auf dem Geraet
/// Renderreste der vorigen Seite mit (fremde Striche/Farben auf der neuen
/// Seite, waehrend der Beamer aus dem Modell korrekt zeichnete). Die
/// Representable liefert darum einen Container, in dem das Canvas
/// ausgetauscht wird; `PKToolPicker` und damit Werkzeug und Farbe leben im
/// Coordinator und bleiben erhalten.
struct PencilCanvasView: UIViewRepresentable {

    /// Anzuzeigende Zeichnung (Quelle: `PresentationViewModel.currentDrawing`).
    let drawing: PKDrawing
    /// Version der programmatischen Zeichnung (Seitenwechsel, Zuruecksetzen) –
    /// nur bei Aenderung wird ein neues Canvas mit dieser Zeichnung eingesetzt
    /// (PKDrawing ist nicht Equatable).
    let drawingVersion: Int
    /// Kanonische Seitengroesse: Rahmen jedes Canvas vom ersten Moment an —
    /// auch bevor SwiftUI den Container layoutet.
    let canonicalSize: CGSize
    /// Meldet die Flaeche beim Entstehen an (`PresentationViewModel.attachDrawingSurface()`)
    /// und liefert Kennung, Zeichnung und Version fuer das erste Canvas.
    let attachSurface: () -> DrawingSurfaceLease
    /// Wird bei jeder Aenderung durch den Nutzer gemeldet (Strichende), mit der
    /// Version, die das meldende Canvas zeigt, und der Kennung der Flaeche.
    let onDrawingChanged: (PKDrawing, Int, Int) -> Void
    /// Swipe nach links (vorwaerts blaettern).
    let onSwipeLeft: () -> Void
    /// Swipe nach rechts (rueckwaerts blaettern).
    let onSwipeRight: () -> Void
    /// Finger-Langdruck auf der Zeichenflaeche; Punkt im kanonischen Raum
    /// (oeffnet das Bild-Einfuege-Menue).
    let onLongPress: (CGPoint) -> Void
    /// Bild per Drag & Drop auf der Zeichenflaeche abgelegt (Bilddaten im
    /// Originalformat, Ablagepunkt im kanonischen Raum).
    let onImageDropped: (Data, CGPoint) -> Void
    /// Im Laserpointer-Modus nimmt der Canvas keine Zeicheneingaben entgegen.
    let isLaserPointerActive: Bool
    /// Werkzeugpalette sichtbar (`PresentationViewModel.isToolPickerVisible`).
    let isToolPickerVisible: Bool
    /// Schaltet Langdruck-/Rechtsklick-Menue und Drop-Ziel (Konfiguration).
    let allowsImageInsertion: Bool
    /// Seite ist gezoomt: Verschieben aktiv, Blaettern per Wischgeste ruht.
    let isZoomed: Bool
    /// Pinch: relativer Faktor seit der letzten Meldung und Ankerpunkt im
    /// kanonischen Raum.
    let onZoom: (CGFloat, CGPoint) -> Void
    /// Verschieben im Zoom: Fingerbewegung seit der letzten Meldung in
    /// Seitenpunkten.
    let onPanZoom: (CGSize) -> Void

    func makeUIView(context: Context) -> UIView {
        let container = CanvasContainerView(frame: CGRect(origin: .zero, size: canonicalSize))
        container.backgroundColor = .clear
        container.isOpaque = false
        let coordinator = context.coordinator
        coordinator.container = container
        coordinator.allowsImageInsertion = allowsImageInsertion
        // Neue Flaeche: beim ViewModel anmelden und das erste Canvas aus der
        // aktuellen Live-Zeichnung befuellen — nie aus einem Zwischenstand.
        // Ab hier sind Meldungen einer frueheren Flaeche wirkungslos.
        let lease = attachSurface()
        coordinator.surface = lease.surface
        coordinator.installCanvas(drawing: lease.drawing, version: lease.version, size: canonicalSize)
        // Sichtbarkeit von ToolPicker und First Responder ueber denselben
        // nachgelagerten Weg wie in updateUIView.
        coordinator.updateResponder(
            laserPointerActive: isLaserPointerActive,
            toolPickerVisible: isToolPickerVisible
        )
        return container
    }

    func updateUIView(_ container: UIView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onDrawingChanged = onDrawingChanged
        coordinator.onSwipeLeftAction = onSwipeLeft
        coordinator.onSwipeRightAction = onSwipeRight
        coordinator.onLongPressAction = onLongPress
        coordinator.onImageDroppedAction = onImageDropped
        coordinator.onZoomAction = onZoom
        coordinator.onPanZoomAction = onPanZoom
        coordinator.isZoomed = isZoomed

        // Neue Version (Seitenwechsel, Zuruecksetzen): frisches Canvas einsetzen.
        // Nutzereingaben aendern die Version nicht — sonst Endlosschleife
        // Delegate → State → Update. Das Einsetzen selbst ist ein addSubview
        // ohne Responder-Wechsel; Wechsel des First Responders und Abbau des
        // alten Canvas folgen in `updateResponder` nach dem Durchlauf.
        if coordinator.canvas?.drawingVersion != drawingVersion {
            coordinator.installCanvas(drawing: drawing, version: drawingVersion, size: canonicalSize)
        }

        // Ein-Finger-Blaettern genau dann, wenn Finger nicht zeichnen duerfen;
        // im Zoom kein Blaettern per Wischgeste.
        coordinator.applyInputPolicy()

        // Laserpointer-Umschaltung (Interaktion, ToolPicker, First Responder)
        // KOMPLETT nach dem laufenden Durchlauf: auch
        // `UIScrollView.setUserInteractionEnabled` gibt den Responder-Status
        // synchron ab und meldet die Hierarchie-Aenderung mitten in den
        // SwiftUI-Update-Durchlauf zurueck — AttributeGraph erkennt einen Ring
        // (gleiches Muster wie PDFView.setDocument, TypstKit 0.2.3).
        coordinator.updateResponder(
            laserPointerActive: isLaserPointerActive,
            toolPickerVisible: isToolPickerVisible
        )
    }

    static func dismantleUIView(_ container: UIView, coordinator: Coordinator) {
        coordinator.tearDown()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onDrawingChanged: onDrawingChanged,
            onSwipeLeft: onSwipeLeft,
            onSwipeRight: onSwipeRight,
            onLongPress: onLongPress,
            onImageDropped: onImageDropped,
            onZoom: onZoom,
            onPanZoom: onPanZoom
        )
    }

    final class Coordinator: NSObject, PKCanvasViewDelegate, UIGestureRecognizerDelegate,
                             UIContextMenuInteractionDelegate, UIDropInteractionDelegate {
        // Der ToolPicker muss stark referenziert bleiben, solange die Flaeche
        // lebt — und ueberdauert den Austausch der Canvas (Werkzeug und Farbe
        // bleiben beim Blaettern erhalten).
        let toolPicker = PKToolPicker()
        /// Kennung dieser Flaeche beim ViewModel (`attachDrawingSurface()`).
        var surface = 0
        /// Abgebaut (`dismantleUIView`): keine Meldungen mehr.
        private var isDismantled = false
        var onDrawingChanged: (PKDrawing, Int, Int) -> Void
        var onSwipeLeftAction: () -> Void
        var onSwipeRightAction: () -> Void
        var onLongPressAction: (CGPoint) -> Void
        var onImageDroppedAction: (Data, CGPoint) -> Void
        var onZoomAction: (CGFloat, CGPoint) -> Void
        var onPanZoomAction: (CGSize) -> Void
        var allowsImageInsertion = false
        var isZoomed = false
        weak var container: UIView?
        /// Das aktive Canvas (zeigt die aktuelle Version).
        private(set) var canvas: MenuSuppressingCanvasView?
        /// Abgeloeste Canvases: ausgeblendet, bis `updateResponder` sie nach
        /// dem SwiftUI-Durchlauf abbaut. Bis dahin duerfen sie noch eine
        /// verspaetete Meldung zu ihrer (alten) Version abgeben.
        private var retiredCanvases: [MenuSuppressingCanvasView] = []
        /// Unterdrueckt Meldungen, die das Abbrechen eines laufenden Strichs
        /// synchron ausloest (abgebrochene Striche werden nicht uebernommen).
        private var isCancellingStroke = false
        /// Laufender Responder-Wechsel; bei schneller Update-Folge zaehlt nur der juengste.
        private var responderChange: Task<Void, Never>?
        /// Ein Textfeld (z. B. die freie Zeiteingabe des Timers) hat gerade den
        /// Fokus. Solange holt sich das Canvas den First Responder nicht zurueck —
        /// sonst nimmt es ihn beim naechsten `updateUIView` (das Erscheinen der
        /// Tastatur bzw. Kurzbefehlsleiste aendert die Geometrie) dem Feld
        /// sofort wieder weg, und das Feld bekommt keinen Cursor (P9).
        private var isTextInputActive = false
        /// Zuletzt gemeldeter Laserpointer-Zustand, fuer das Zurueckholen des
        /// First Responders nach Ende einer Texteingabe.
        private var laserPointerActive = false
        /// Zuletzt gemeldete Sichtbarkeit der Palette, ebenfalls dafuer.
        private var toolPickerVisible = true

        init(
            onDrawingChanged: @escaping (PKDrawing, Int, Int) -> Void,
            onSwipeLeft: @escaping () -> Void,
            onSwipeRight: @escaping () -> Void,
            onLongPress: @escaping (CGPoint) -> Void,
            onImageDropped: @escaping (Data, CGPoint) -> Void,
            onZoom: @escaping (CGFloat, CGPoint) -> Void,
            onPanZoom: @escaping (CGSize) -> Void
        ) {
            self.onDrawingChanged = onDrawingChanged
            self.onSwipeLeftAction = onSwipeLeft
            self.onSwipeRightAction = onSwipeRight
            self.onLongPressAction = onLongPress
            self.onImageDroppedAction = onImageDropped
            self.onZoomAction = onZoom
            self.onPanZoomAction = onPanZoom
            super.init()
            let center = NotificationCenter.default
            for name in [UITextField.textDidBeginEditingNotification, UITextView.textDidBeginEditingNotification] {
                center.addObserver(self, selector: #selector(textInputDidBegin), name: name, object: nil)
            }
            for name in [UITextField.textDidEndEditingNotification, UITextView.textDidEndEditingNotification] {
                center.addObserver(self, selector: #selector(textInputDidEnd), name: name, object: nil)
            }
        }

        @objc private func textInputDidBegin() {
            isTextInputActive = true
        }

        /// Texteingabe beendet (Return, Popover geschlossen): Canvas wieder
        /// First Responder, damit die Werkzeugpalette wie zuvor erscheint.
        @objc private func textInputDidEnd() {
            isTextInputActive = false
            guard !isDismantled else { return }
            updateResponder(laserPointerActive: laserPointerActive, toolPickerVisible: toolPickerVisible)
        }

        // MARK: - Canvas-Austausch

        /// Setzt ein frisches Canvas mit der Zeichnung ein und loest das
        /// bisherige ab. Kein Responder-Wechsel hier (Aufruf aus
        /// make-/updateUIView): das alte Canvas wird nur ausgeblendet und sein
        /// laufender Strich abgebrochen; das Umhaengen von First Responder und
        /// ToolPicker uebernimmt `updateResponder`.
        func installCanvas(drawing: PKDrawing, version: Int, size: CGSize) {
            guard let container else { return }
            if let old = canvas {
                // Undo-Verlauf sofort leeren, nicht erst beim Abbau: Bis dahin
                // ist das alte Canvas noch First Responder, und ein Tipp auf
                // Rueckgaengig wuerde die verlassene Seite veraendern.
                old.retire()
                // Laufenden Strich abbrechen, damit er weder unsichtbar
                // weiterlaeuft noch in die neue Seite rutscht. Das Abschalten
                // des Recognizers bricht nur Touches ab und aendert weder
                // Responder-Status noch SwiftUI-Hierarchie — unbedenklich im
                // Update-Durchlauf. Das alte Canvas nimmt danach keine
                // Eingaben mehr an; es wird ohnehin abgebaut.
                isCancellingStroke = true
                old.drawingGestureRecognizer.isEnabled = false
                isCancellingStroke = false
                old.isHidden = true
                retiredCanvases.append(old)
            }
            // Rahmen VOR der Zeichnung setzen: ein Canvas, das seine Zeichnung
            // mit Groesse null bekommt (Container in `makeUIView` noch nicht
            // layoutet), zeigte sie erst nach dem naechsten Austausch.
            //
            // WICHTIG: immer die kanonische Groesse der NEUEN Seite, nie
            // `container.bounds`; auch der Container fuehrt nur sie nach. Beim
            // Seitenwechsel traegt der Container noch die Masse der vorigen
            // Seite (z. B. 1024×724 statt 1024×575,5);
            // ein so erzeugtes und danach verkleinertes PKCanvasView wechselt
            // beim ersten Strich auf einen anderen Renderpfad (Kachelebene
            // ausgeblendet, eigenes PKTiledCanvasView) und zeigte Striche gar
            // nicht oder nur teilweise, obwohl sie gespeichert wurden (P6).
            let frame = CGRect(origin: .zero, size: size)
            (container as? CanvasContainerView)?.canvasSize = size
            let new = makeCanvas(drawing: drawing, version: version, frame: frame)
            container.addSubview(new)
            toolPicker.addObserver(new)
            canvas = new
        }

        /// Baut ein Canvas mit allen Gesten, Interaktionen und der Zeichnung.
        /// Die Zeichnung wird VOR dem Setzen des Delegates zugewiesen — die
        /// programmatische Uebernahme erzeugt so keine Meldung.
        private func makeCanvas(drawing: PKDrawing, version: Int, frame: CGRect) -> MenuSuppressingCanvasView {
            let canvas = MenuSuppressingCanvasView(frame: frame)
            // Kein Scrollen/Zoomen: das Canvas liegt deckungsgleich ueber dem
            // Seitenbild. Inhaltskoordinaten == View-Koordinaten == kanonischer
            // Raum: keine Safe-Area-Einrueckung (UIScrollView rueckt sonst je
            // nach Lage im Fenster ein — Modus, Hoch/Quer —, und Striche
            // erschienen woanders, als sie gespeichert werden), kein Versatz.
            canvas.isScrollEnabled = false
            canvas.contentInsetAdjustmentBehavior = .never
            canvas.contentInset = .zero
            canvas.contentOffset = .zero
            canvas.minimumZoomScale = 1
            canvas.maximumZoomScale = 1
            // Pfeiltasten gehoeren dem Blaettern (E18, PresentationKeyboardShortcuts),
            // nicht dem Tastatur-Scrollen der Scroll-View.
            canvas.allowsKeyboardScrolling = false
            // Den Rahmen fuehrt der Container (`CanvasContainerView`).
            canvas.autoresizingMask = []
            canvas.drawingVersion = version
            canvas.drawing = drawing
            canvas.delegate = self
            // Systemeinstellung „Nur mit Apple Pencil zeichnen" entscheidet, ob Finger zeichnen.
            canvas.drawingPolicy = .default
            canvas.backgroundColor = .clear
            canvas.isOpaque = false
            canvas.accessibilityIdentifier = "praesentation.canvas"
            // Laserpointer-Zustand uebernimmt `updateResponder`; bis dahin wie
            // der Vorgaenger, damit kein Strich durchrutscht.
            canvas.isUserInteractionEnabled = self.canvas?.isUserInteractionEnabled ?? true

            // Zwei-Finger-Swipes fuer die Seitennavigation.
            let left = UISwipeGestureRecognizer(target: self, action: #selector(swipeLeft))
            left.direction = .left
            left.numberOfTouchesRequired = 2
            canvas.addGestureRecognizer(left)

            let right = UISwipeGestureRecognizer(target: self, action: #selector(swipeRight))
            right.direction = .right
            right.numberOfTouchesRequired = 2
            canvas.addGestureRecognizer(right)
            canvas.twoFingerRecognizers = [left, right]

            // Zoom: Pinch und Zwei-Finger-Verschieben (Trackpad: Pinch bzw.
            // Scrollen). Ohne Pencil — ein Stift zeichnet immer. Der Delegate
            // laesst beide gleichzeitig mit PencilKits Zeichen-Recognizer
            // beginnen (sonst blockiert ein bereits angesetzter Finger-Strich
            // den Pinch); der angesetzte Strich wird beim Beginn verworfen.
            let fingerTypes = [UITouch.TouchType.direct, .indirect, .indirectPointer]
                .map { $0.rawValue as NSNumber }
            let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinch(_:)))
            pinch.allowedTouchTypes = fingerTypes
            pinch.delegate = self
            canvas.addGestureRecognizer(pinch)

            let pan = UIPanGestureRecognizer(target: self, action: #selector(pan(_:)))
            pan.allowedTouchTypes = fingerTypes
            pan.minimumNumberOfTouches = 2
            pan.maximumNumberOfTouches = 2
            pan.allowedScrollTypesMask = .all
            pan.delegate = self
            canvas.addGestureRecognizer(pan)

            // Ein-Finger-Swipes nur, wenn Finger nicht zeichnen (Pencil-only aktiv).
            // `prefersPencilOnlyDrawing` kann sich zur Laufzeit aendern – die Recognizer
            // werden darum immer angelegt und in `applyInputPolicy` per `isEnabled` geschaltet.
            let oneFingerLeft = UISwipeGestureRecognizer(target: self, action: #selector(swipeLeft))
            oneFingerLeft.direction = .left
            oneFingerLeft.numberOfTouchesRequired = 1
            oneFingerLeft.allowedTouchTypes = [UITouch.TouchType.direct.rawValue as NSNumber]
            canvas.addGestureRecognizer(oneFingerLeft)
            canvas.oneFingerRecognizers.append(oneFingerLeft)

            let oneFingerRight = UISwipeGestureRecognizer(target: self, action: #selector(swipeRight))
            oneFingerRight.direction = .right
            oneFingerRight.numberOfTouchesRequired = 1
            oneFingerRight.allowedTouchTypes = [UITouch.TouchType.direct.rawValue as NSNumber]
            canvas.addGestureRecognizer(oneFingerRight)
            canvas.oneFingerRecognizers.append(oneFingerRight)

            if allowsImageInsertion {
                // Finger-Langdruck oeffnet das Bild-Einfuege-Menue. Nur direkte Touches:
                // ein ruhender Pencil soll weiter zeichnen. Die Erkennung bricht den
                // laufenden Zeichen-Touch ab (cancelsTouchesInView), ein etwaiger
                // Punktansatz verschwindet damit wieder.
                //
                // WICHTIG: Der Delegate erlaubt die gleichzeitige Erkennung mit dem
                // Zeichen-Recognizer von PencilKit. Der beginnt seinen Strich sofort
                // bei Touch-Down — sobald ein Recognizer `began` meldet, setzt UIKit
                // alle anderen desselben Touches ohne diese Erlaubnis auf `failed`;
                // der Langdruck wuerde also nie erkannt.
                let longPress = UILongPressGestureRecognizer(target: self, action: #selector(longPress(_:)))
                longPress.allowedTouchTypes = [UITouch.TouchType.direct.rawValue as NSNumber]
                longPress.delegate = self
                canvas.addGestureRecognizer(longPress)

                // Mac (Designed for iPad) sowie iPad mit Maus/Trackpad: Rechtsklick
                // bzw. Sekundaerklick oeffnet dasselbe Menue — Zeigereingaben sind
                // `indirectPointer`-Touches, die der Langdruck oben gar nicht sieht.
                let rightClick = UITapGestureRecognizer(target: self, action: #selector(rightClick(_:)))
                rightClick.allowedTouchTypes = [UITouch.TouchType.indirectPointer.rawValue as NSNumber]
                rightClick.buttonMaskRequired = .secondary
                rightClick.delegate = self
                canvas.addGestureRecognizer(rightClick)

                // iPad-App auf dem Mac: Der Rechtsklick laeuft dort ueber die
                // Kontextmenue-Maschinerie und erreicht den Tap-Recognizer oben nicht
                // verlaesslich. Eine eigene UIContextMenuInteraction faengt ihn ab;
                // der Delegate oeffnet das Einfuege-Menue und praesentiert selbst kein
                // UIKit-Menue (nil). Nur auf dem Mac — auf dem iPad wuerde die
                // Interaktion auch auf Finger-Langdruck reagieren und sich mit dem
                // Langdruck-Recognizer doppeln.
                if ProcessInfo.processInfo.isiOSAppOnMac {
                    canvas.addInteraction(UIContextMenuInteraction(delegate: self))
                }

                // Zeichenflaeche als Drop-Ziel: Bilder aus Fotos, Dateien, Safari oder
                // dem Finder (Mac) landen direkt am Ablagepunkt.
                canvas.addInteraction(UIDropInteraction(delegate: self))
            }
            return canvas
        }

        /// Ein-Finger-Blaettern genau dann, wenn Finger nicht zeichnen duerfen;
        /// im Zoom ruht jedes Blaettern per Wischgeste.
        func applyInputPolicy() {
            let pencilOnly = UIPencilInteraction.prefersPencilOnlyDrawing
            let oneFinger = pencilOnly && !isZoomed
            for recognizer in canvas?.oneFingerRecognizers ?? [] where recognizer.isEnabled != oneFinger {
                recognizer.isEnabled = oneFinger
            }
            for recognizer in canvas?.twoFingerRecognizers ?? [] where recognizer.isEnabled == isZoomed {
                recognizer.isEnabled = !isZoomed
            }
        }

        /// Setzt Interaktion, ToolPicker-Sichtbarkeit und First-Responder-Status
        /// des aktiven Canvas **nach** dem laufenden SwiftUI-Durchlauf und baut
        /// abgeloeste Canvases ab — all das aendert die View-Hierarchie bzw.
        /// den Responder synchron und darf nicht aus `updateUIView` heraus
        /// direkt erfolgen.
        func updateResponder(laserPointerActive: Bool, toolPickerVisible: Bool) {
            self.laserPointerActive = laserPointerActive
            self.toolPickerVisible = toolPickerVisible
            responderChange?.cancel()
            responderChange = Task { @MainActor in
                guard !Task.isCancelled, let canvas else { return }
                // Jede Mutation nur bei tatsaechlicher Aenderung — die Task-Folge
                // konvergiert damit, statt weitere Update-Durchlaeufe anzustossen.
                // Im Laserpointer-Modus liegt die Erfassungsflaeche ueber dem
                // Canvas; das Canvas nimmt dann keine Eingaben mehr an.
                if canvas.isUserInteractionEnabled != !laserPointerActive {
                    canvas.isUserInteractionEnabled = !laserPointerActive
                }
                // Sichtbarkeit fuer das neue Canvas VOR dem Responder-Wechsel
                // setzen: der Picker wandert dann ohne Ausblenden vom alten zum
                // neuen Canvas. Ausblenden aendert nur die Sichtbarkeit — Werkzeug,
                // Farbe und Lage haelt derselbe `toolPicker`.
                toolPicker.setVisible(toolPickerVisible, forFirstResponder: canvas)
                // Erst nach Einbau in die View-Hierarchie moeglich (in makeUIView zu frueh).
                // Nicht, solange ein Textfeld den Fokus hat (P9).
                if !laserPointerActive, !isTextInputActive, canvas.window != nil, !canvas.isFirstResponder {
                    canvas.becomeFirstResponder()
                }
                retireOldCanvases()
            }
        }

        /// Baut abgeloeste Canvases ab: vom ToolPicker abmelden, aus der
        /// Hierarchie nehmen. Ihr Undo-Verlauf ist bereits beim Austausch
        /// geleert (`retire()`, eigener Verlauf je Canvas) — ueber die
        /// Rueckgaengig-Taste ist kein abgeloestes Canvas mehr erreichbar.
        private func retireOldCanvases() {
            guard !retiredCanvases.isEmpty else { return }
            for old in retiredCanvases {
                toolPicker.setVisible(false, forFirstResponder: old)
                toolPicker.removeObserver(old)
                old.retire()
                if old.isFirstResponder { old.resignFirstResponder() }
                old.removeFromSuperview()
            }
            retiredCanvases.removeAll()
        }

        /// Abbau der gesamten Flaeche (Praesentation beendet oder SwiftUI
        /// baut die Representable neu auf). Danach meldet keines ihrer
        /// Canvases mehr etwas — eine Nachfolgeflaeche ist ohnehin aus der
        /// Live-Zeichnung befuellt, und das ViewModel nimmt nur noch deren
        /// Meldungen an.
        func tearDown() {
            isDismantled = true
            responderChange?.cancel()
            responderChange = nil
            for old in retiredCanvases + [canvas].compactMap({ $0 }) {
                old.retire()
                old.delegate = nil
                old.drawingGestureRecognizer.isEnabled = false
                toolPicker.setVisible(false, forFirstResponder: old)
                toolPicker.removeObserver(old)
            }
            retiredCanvases.removeAll()
        }

        // MARK: - PKCanvasViewDelegate

        /// Meldet die Zeichnung mit der Version des meldenden Canvas und der
        /// Kennung der Flaeche — auch ein bereits abgeloestes Canvas meldet so
        /// korrekt zu seiner Seite (E2). Ein abgeloestes Canvas kann nur noch
        /// den echten letzten Strich nachmelden: Eingaben sind aus, sein
        /// Undo-Verlauf ist leer und nimmt nichts mehr auf.
        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            guard !isCancellingStroke, !isDismantled,
                  let canvasView = canvasView as? MenuSuppressingCanvasView else { return }
            onDrawingChanged(canvasView.drawing, canvasView.drawingVersion, surface)
        }

        @objc func swipeLeft() { onSwipeLeftAction() }
        @objc func swipeRight() { onSwipeRightAction() }

        // MARK: - Zoom-Gesten

        /// Meldet den Faktor seit der letzten Meldung (danach auf 1 zurueck)
        /// samt Mittelpunkt der Finger. Das Canvas liegt in kanonischer Groesse
        /// — die Position ist auch im Zoom bereits kanonisch.
        @objc func pinch(_ recognizer: UIPinchGestureRecognizer) {
            guard let canvas = recognizer.view as? PKCanvasView else { return }
            if recognizer.state == .began { discardFingerStroke(on: canvas) }
            guard recognizer.state == .began || recognizer.state == .changed else { return }
            onZoomAction(recognizer.scale, recognizer.location(in: canvas))
            recognizer.scale = 1
        }

        /// Meldet die Bewegung seit der letzten Meldung in Seitenpunkten. Die
        /// Translation wird im Fensterraum gelesen — das Canvas selbst
        /// verschiebt sich waehrend der Geste — und durch die Gesamtskalierung
        /// (Einpassung × Zoom) geteilt.
        @objc func pan(_ recognizer: UIPanGestureRecognizer) {
            guard let canvas = recognizer.view as? PKCanvasView else { return }
            if recognizer.state == .began { discardFingerStroke(on: canvas) }
            guard recognizer.state == .began || recognizer.state == .changed else { return }
            let translation = recognizer.translation(in: nil)
            recognizer.setTranslation(.zero, in: nil)
            let scale = Self.displayScale(of: canvas)
            guard scale > 0 else { return }
            onPanZoomAction(CGSize(width: translation.x / scale, height: translation.y / scale))
        }

        /// Verwirft einen beim Ansetzen der Zwei-Finger-Geste begonnenen
        /// Finger-Strich. Im Pencil-only-Betrieb zeichnen Finger nicht — ein
        /// laufender Pencil-Strich bleibt dann unberuehrt.
        private func discardFingerStroke(on canvas: PKCanvasView) {
            guard !UIPencilInteraction.prefersPencilOnlyDrawing else { return }
            isCancellingStroke = true
            canvas.drawingGestureRecognizer.isEnabled = false
            canvas.drawingGestureRecognizer.isEnabled = true
            isCancellingStroke = false
        }

        /// Bildschirmpunkte je kanonischem Punkt (Einpassung × Zoom).
        private static func displayScale(of view: UIView) -> CGFloat {
            let origin = view.convert(CGPoint.zero, to: nil)
            let unit = view.convert(CGPoint(x: 1, y: 0), to: nil)
            return hypot(unit.x - origin.x, unit.y - origin.y)
        }

        /// Das Canvas liegt in kanonischer Groesse – die Touch-Position ist
        /// damit bereits eine kanonische Koordinate.
        @objc func longPress(_ recognizer: UILongPressGestureRecognizer) {
            guard recognizer.state == .began, let canvas = recognizer.view as? PKCanvasView else { return }
            // Den waehrend des Haltens angesetzten Strich abbrechen:
            // `cancelsTouchesInView` erreicht nur die View, nicht den
            // Zeichen-Recognizer — kurzes Deaktivieren setzt ihn zurueck.
            canvas.drawingGestureRecognizer.isEnabled = false
            canvas.drawingGestureRecognizer.isEnabled = true
            onLongPressAction(recognizer.location(in: canvas))
        }

        /// Sekundaerklick (Maus/Trackpad) — gleiche Aktion wie der Langdruck.
        @objc func rightClick(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, let canvas = recognizer.view else { return }
            onLongPressAction(recognizer.location(in: canvas))
        }

        /// Mac-Rechtsklick (UIContextMenuInteraction): oeffnet das
        /// Einfuege-Menue; `nil` unterdrueckt das UIKit-eigene Kontextmenue.
        /// Die Position ist in Canvas-Koordinaten — also bereits kanonisch.
        func contextMenuInteraction(
            _ interaction: UIContextMenuInteraction,
            configurationForMenuAtLocation location: CGPoint
        ) -> UIContextMenuConfiguration? {
            onLongPressAction(location)
            return nil
        }

        // MARK: - Drag & Drop

        func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
            session.hasItemsConforming(toTypeIdentifiers: [UTType.image.identifier])
        }

        func dropInteraction(
            _ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession
        ) -> UIDropProposal {
            UIDropProposal(operation: .copy)
        }

        /// Das Canvas liegt in kanonischer Groesse — der Ablagepunkt ist damit
        /// bereits kanonisch. Die Daten werden im Originalformat geladen (das
        /// ViewModel normalisiert selbst); bei mehreren Items zaehlt das erste
        /// Bild.
        func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
            guard let canvas = interaction.view else { return }
            let point = session.location(in: canvas)
            let provider = session.items
                .map(\.itemProvider)
                .first { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) }
            guard let provider else { return }
            provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                guard let data else { return }
                // Die Completion kommt auf einer Hintergrund-Queue an.
                Task { @MainActor in self.onImageDroppedAction(data, point) }
            }
        }

        /// Gesetzt fuer Langdruck, Rechtsklick, Pinch und Verschieben: alle
        /// muessen neben PencilKits sofort beginnendem Zeichen-Recognizer
        /// bestehen duerfen, sonst werden sie nie erkannt. Pinch und
        /// Verschieben laufen zusammen, aber nie gleichzeitig mit dem
        /// Blaettern per Zwei-Finger-Swipe (sonst blaettert ein schneller Pinch).
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            let isZoomGesture = gestureRecognizer is UIPinchGestureRecognizer
                || gestureRecognizer is UIPanGestureRecognizer
            if isZoomGesture, otherGestureRecognizer is UISwipeGestureRecognizer {
                return false
            }
            return true
        }

        /// Verschieben nur im Zoom — ohne Zoom gehoert die Zwei-Finger-Bewegung
        /// dem Blaettern.
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            if gestureRecognizer is UIPanGestureRecognizer {
                return isZoomed
            }
            return true
        }
    }
}
