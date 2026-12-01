//
//  PresentationKeyboardShortcuts.swift
//  PresentationUIKit
//
//  Tastenkuerzel der Praesentation mit Hardware-Tastatur (iPad, Mac): ⌘1–⌘4
//  fuer die Ansichtsmodi (⌘4 nur mit Begleitspalte), ⌘+ / ⌘− / ⌘0 fuer den Zoom,
//  ← / → zum Blaettern (E18). Unsichtbare Schaltflaechen
//  ausserhalb der Steuerleiste — die Kuerzel wirken auch bei eingeklappter
//  Leiste, und die Titel erscheinen in der ⌘-Uebersicht des iPads.
//

import Combine
import SwiftUI
import UIKit

struct PresentationKeyboardShortcuts: View {

    let viewModel: PresentationViewModel
    /// false bei kompakter Breite oder abgeschalteten Modi: keine ⌘1–⌘4.
    let allowsLayoutShortcuts: Bool

    /// Ein Textfeld hat den Fokus (Timer-Eingabe, Textelemente der Folie):
    /// Die Pfeiltasten bewegen dort den Cursor und blaettern nicht.
    @State private var isEditingText = false

    var body: some View {
        ZStack {
            if allowsLayoutShortcuts {
                ForEach(viewModel.availablePresenterLayouts) { layout in
                    Button(viewModel.title(for: layout)) {
                        viewModel.selectPresenterLayout(layout)
                    }
                    .keyboardShortcut(layout.shortcutKey, modifiers: .command)
                }
            }
            Button(localized("Vergrößern")) { viewModel.zoomIn() }
                .keyboardShortcut("+", modifiers: .command)
            // US-Tastatur: „+“ liegt auf ⇧=, ueblich ist dort ⌘=.
            Button(localized("Vergrößern")) { viewModel.zoomIn() }
                .keyboardShortcut("=", modifiers: .command)
            Button(localized("Verkleinern")) { viewModel.zoomOut() }
                .keyboardShortcut("-", modifiers: .command)
            Button(localized("Originalgröße")) { viewModel.resetZoom() }
                .keyboardShortcut("0", modifiers: .command)

            // Blaettern wie die Pfeile der Steuerleiste; in der Begleitspalte
            // die Hauptseiten. Die Kuerzel haengen am Hosting-Controller und
            // liegen damit in der Responder-Kette des Canvas (meist First
            // Responder); dessen Pfeiltasten-Scrollen ist abgeschaltet
            // (`allowsKeyboardScrolling`, PencilCanvasView). Abgeschaltet,
            // solange ein Textfeld editiert wird.
            Group {
                Button(localized("Vorige Seite")) { viewModel.showPreviousPage() }
                    .keyboardShortcut(.leftArrow, modifiers: [])
                Button(localized("Nächste Seite")) { viewModel.showNextPage() }
                    .keyboardShortcut(.rightArrow, modifiers: [])
            }
            .disabled(isEditingText)
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
        .onReceive(Self.textEditingChanges) { isEditingText = $0 }
    }

    /// Beginn (true) und Ende (false) einer Texteingabe in Textfeld oder Textview.
    private static let textEditingChanges: AnyPublisher<Bool, Never> = {
        let center = NotificationCenter.default
        return Publishers.MergeMany(
            center.publisher(for: UITextField.textDidBeginEditingNotification).map { _ in true }.eraseToAnyPublisher(),
            center.publisher(for: UITextView.textDidBeginEditingNotification).map { _ in true }.eraseToAnyPublisher(),
            center.publisher(for: UITextField.textDidEndEditingNotification).map { _ in false }.eraseToAnyPublisher(),
            center.publisher(for: UITextView.textDidEndEditingNotification).map { _ in false }.eraseToAnyPublisher()
        )
        .eraseToAnyPublisher()
    }()
}
