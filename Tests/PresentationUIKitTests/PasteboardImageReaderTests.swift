//
//  PasteboardImageReaderTests.swift
//  PresentationUIKitTests
//
//  Bild aus der Zwischenablage: Typangaben und Laden ueber NSItemProvider,
//  ohne die echte Zwischenablage anzufassen.
//

import Foundation
import Testing
import UIKit
@testable import PresentationUIKit

@Suite("PasteboardImageReader")
struct PasteboardImageReaderTests {

    private static func samplePNG() -> Data {
        UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).pngData { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
    }

    /// Provider mit verzoegert gelieferten Daten; nil = Zusage nicht eingeloest.
    private static func provider(_ type: String, data: Data?) -> NSItemProvider {
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: type, visibility: .all) { completion in
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.05) {
                completion(data, data == nil ? CocoaError(.fileReadUnknown) : nil)
            }
            return nil
        }
        return provider
    }

    @Test("Bildtypen werden an der Typangabe erkannt", arguments: [
        ([["public.png"]], true),
        ([["public.jpeg"]], true),
        ([["public.image"]], true),
        ([["public.utf8-plain-text"], ["public.png"]], true),
        ([["public.utf8-plain-text", "public.url"]], false),
        ([["com.adobe.pdf"]], false),
        ([], false),
    ])
    func containsImage(types: [[String]], expected: Bool) {
        #expect(PasteboardImageReader.containsImage(types: types) == expected)
    }

    @Test("Zugesagte Bilddaten werden im Original geladen", arguments: [
        "public.png", "public.jpeg", "public.image",
    ])
    func imageData_loadsPromisedData(type: String) async {
        let png = Self.samplePNG()
        let result = await PasteboardImageReader.imageData(from: [Self.provider(type, data: png)])
        #expect(result == png)
    }

    @Test("Ein Bild hinter einem Textobjekt wird gefunden")
    func imageData_findsImageInLaterItem() async {
        let png = Self.samplePNG()
        let result = await PasteboardImageReader.imageData(from: [
            Self.provider("public.utf8-plain-text", data: Data("Hallo".utf8)),
            Self.provider("public.png", data: png),
        ])
        #expect(result == png)
    }

    @Test("Nicht eingeloeste und unlesbare Angebote werden uebersprungen")
    func imageData_skipsFailingOffers() async {
        let png = Self.samplePNG()
        let result = await PasteboardImageReader.imageData(from: [
            Self.provider("public.png", data: nil),
            Self.provider("public.jpeg", data: Data("kein bild".utf8)),
            Self.provider("public.png", data: png),
        ])
        #expect(result == png)
    }

    @Test("Ohne Bild bleibt das Ergebnis leer")
    func imageData_withoutImage_nil() async {
        let text = Self.provider("public.utf8-plain-text", data: Data("Hallo".utf8))
        #expect(await PasteboardImageReader.imageData(from: [text]) == nil)
        #expect(await PasteboardImageReader.imageData(from: []) == nil)
    }
}
