//
//  PasteboardImageReader.swift
//  PresentationUIKit
//
//  Bild aus der Zwischenablage. `UIPasteboard.image` sieht nur das ERSTE Objekt
//  der Ablage und nur die festen UIKit-Bildtypen; ein Bild hinter einem Text
//  oder eines, das allgemein als `public.image` angeboten wird, meldet es als
//  nil. Gelesen wird darum ueber die `itemProviders` aller Objekte (wie beim
//  Drop), die auch zugesagte Daten abwarten.
//

import ImageIO
import UIKit
import UniformTypeIdentifiers

enum PasteboardImageReader {

    /// Ob ein Bild angeboten wird. Fragt nur die Typangaben ab, keine Inhalte —
    /// das loest die Systemfrage „Einsetzen erlauben?“ nicht aus.
    static func hasImage(in pasteboard: UIPasteboard) -> Bool {
        pasteboard.hasImages || containsImage(types: pasteboard.types(forItemSet: nil) ?? [])
    }

    /// Ob eines der Objekte (je eine Typliste) einen Bildtyp traegt.
    static func containsImage(types: [[String]]) -> Bool {
        types.contains { !imageTypes(in: $0).isEmpty }
    }

    /// Bildtypen eines Objekts in angebotener Reihenfolge (bevorzugter zuerst).
    static func imageTypes(in identifiers: [String]) -> [String] {
        identifiers.filter { UTType($0)?.conforms(to: .image) == true }
    }

    /// Bilddaten des ersten lesbaren Bildes im Originalformat. Liest den Inhalt
    /// und darf nur auf Wunsch des Nutzers laufen (Systemfrage).
    static func imageData(in pasteboard: UIPasteboard) async -> Data? {
        if let data = await imageData(from: pasteboard.itemProviders) { return data }
        return pasteboard.image?.pngData()
    }

    /// Probiert alle Objekte und Bildtypen durch, bis einer dekodierbare Daten
    /// liefert — eine nicht eingeloeste Zusage verdeckt die naechste nicht.
    static func imageData(from providers: [NSItemProvider]) async -> Data? {
        for provider in providers {
            for type in imageTypes(in: provider.registeredTypeIdentifiers) {
                if let data = await loadData(type, from: provider), isDecodable(data) { return data }
            }
        }
        return nil
    }

    private static func loadData(_ type: String, from provider: NSItemProvider) async -> Data? {
        await withCheckedContinuation { continuation in
            // Die Completion kommt auf einer Hintergrund-Queue an.
            _ = provider.loadDataRepresentation(forTypeIdentifier: type) { data, _ in
                continuation.resume(returning: data)
            }
        }
    }

    private static func isDecodable(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return false }
        return CGImageSourceGetCount(source) > 0
    }
}
