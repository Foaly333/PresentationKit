//
//  PresenterLayout.swift
//  PresentationUIKit
//
//  Ansichtsmodi des Praesentatorgeraets: Vollbild (nur die Folie), Vorschau
//  (dazu die naechste Folie, Uhrzeit und Timer) und Regie (dazu Phase,
//  Soll-Stand und naechste Phase). Der Beamer zeigt in jedem Modus nur die
//  Folie. Die Begleitspalte (Begleitseiten der App, etwa Loesungen) gibt es
//  nur, wenn die Sitzung einen `PresentationCompanion` traegt; Name und Symbol
//  liefert dann der Companion. Dazu die Aufteilung der Flaeche in Folie und
//  Nebenspalte.
//

import CoreGraphics
import SwiftUI

/// Ansichtsmodus des Praesentatorgeraets (paketintern; oeffentlich ist nur
/// der Schalter `PresentationConfiguration.showsPresenterLayouts`).
nonisolated enum PresenterLayout: String, CaseIterable, Identifiable, Sendable {
    case fullscreen
    case preview
    case director
    case companion

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fullscreen: localized("Vollbild")
        case .preview: localized("Vorschau")
        case .director: localized("Regie")
        case .companion: localized("Begleitspalte")
        }
    }

    var systemImage: String {
        switch self {
        case .fullscreen: "rectangle.inset.filled"
        case .preview: "rectangle.split.2x1"
        case .director: "list.bullet.rectangle"
        case .companion: "doc.on.doc"
        }
    }

    /// Suffix des Accessibility-Identifiers (`praesentation.ansichtsmodus.<suffix>`).
    var identifierSuffix: String {
        switch self {
        case .fullscreen: "vollbild"
        case .preview: "vorschau"
        case .director: "regie"
        case .companion: "begleitspalte"
        }
    }

    /// Tastenkuerzel mit ⌘: 1, 2, 3, 4.
    var shortcutKey: KeyEquivalent {
        switch self {
        case .fullscreen: "1"
        case .preview: "2"
        case .director: "3"
        case .companion: "4"
        }
    }
}

/// Aufteilung der verfuegbaren Flaeche in Folie und Nebenspalte: im
/// Querformat die Spalte rechts, im Hochformat darunter.
struct PresenterLayoutMetrics: Equatable {

    static let spacing: CGFloat = 12
    /// Hoehe, die unten fuer Steuerleiste bzw. eingeklapptes Symbol frei bleibt.
    static let toolbarReserve: CGFloat = 80

    let slideSize: CGSize
    let columnSize: CGSize
    /// true: Spalte rechts neben der Folie; false: darunter.
    let isColumnBeside: Bool

    /// - Parameter isEvenSplit: Begleitspalte — Folie und Spalte teilen sich
    ///   die Flaeche haelftig, damit die Begleitseite gut lesbar bleibt.
    init(available: CGSize, pageAspectRatio: CGFloat, isEvenSplit: Bool = false) {
        let width = max(available.width, 0)
        let height = max(available.height, 0)
        let aspect = pageAspectRatio > 0 ? pageAspectRatio : 4.0 / 3.0
        if isEvenSplit {
            // Nebeneinander oder untereinander — je nachdem, wo eine Seite im
            // Format der Folie groesser erscheint (Hochformat-Blaetter stehen
            // auch im Hochformat des iPads besser nebeneinander).
            let halfWidth = max((width - Self.spacing) / 2, 0)
            let halfHeight = max((height - Self.spacing) / 2, 0)
            let besideScale = min(halfWidth / aspect, height)
            let belowScale = min(width / aspect, halfHeight)
            isColumnBeside = besideScale >= belowScale
            if isColumnBeside {
                slideSize = CGSize(width: halfWidth, height: height)
                columnSize = CGSize(width: halfWidth, height: height)
            } else {
                slideSize = CGSize(width: width, height: halfHeight)
                columnSize = CGSize(width: width, height: halfHeight)
            }
        } else if width >= height {
            let column = min(max(width * 0.3, 280), 420)
            isColumnBeside = true
            slideSize = CGSize(width: max(width - column - Self.spacing, 0), height: height)
            columnSize = CGSize(width: column, height: height)
        } else {
            let slideHeight = min(width / aspect, height * 0.62)
            isColumnBeside = false
            slideSize = CGSize(width: width, height: slideHeight)
            columnSize = CGSize(width: width, height: max(height - slideHeight - Self.spacing, 0))
        }
    }
}
