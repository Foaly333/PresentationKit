//
//  PresentationCompanion.swift
//  PresentationCoreKit
//
//  Begleitseiten: zu jeder Praesentationsseite kann die App eine Folge
//  eigener Seitenbilder liefern, die nur auf dem Praesentatorgeraet in einer
//  Nebenspalte erscheinen (Modus „Begleitspalte“) — nie auf dem Beamer. Was
//  die Seiten bedeuten (etwa Loesungen eines Arbeitsblatts), weiss nur die
//  App; das Paket kennt nur Bilder, eine Gruppe und eine Startposition.
//

import Foundation

/// Begleitseiten zu einer Praesentationsseite.
///
/// Seiten derselben Gruppe (`groupID`, z. B. ein Material) teilen sich eine
/// Bildfolge; die Spalte blaettert in ihr unabhaengig von der Praesentation.
/// `startIndex` ist die Begleitseite, die zur jeweiligen Praesentationsseite
/// passt — beim Wechsel auf eine Seite springt die Spalte dorthin, solange der
/// Nutzer in der Gruppe nicht selbst geblaettert hat.
public struct CompanionPages {

    /// Stabile Kennung der Bildfolge (z. B. die ID eines Materials).
    public let groupID: String
    /// Anzahl der Begleitseiten; 0 gilt wie „keine Begleitseiten“.
    public let pageCount: Int
    /// Zur Praesentationsseite passende Begleitseite (0-basiert; wird auf
    /// `0..<pageCount` begrenzt).
    public let startIndex: Int
    /// Liefert die Bilddaten (PNG, JPEG …) der Begleitseite mit dem Index.
    /// Wird erst beim Anzeigen gerufen — nicht alle Bilder muessen im
    /// Speicher liegen. Laeuft in der Isolation des Aufrufers (MainActor);
    /// Dateizugriffe markiert die App bei Bedarf selbst als `@concurrent`.
    public let loadImageData: (Int) async -> Data?

    /// Begleitseiten mit Lader je Bild.
    public init(
        groupID: String,
        pageCount: Int,
        startIndex: Int = 0,
        loadImageData: @escaping (Int) async -> Data?
    ) {
        self.groupID = groupID
        self.pageCount = max(pageCount, 0)
        self.startIndex = startIndex
        self.loadImageData = loadImageData
    }

    /// Begleitseiten aus bereits geladenen Bilddaten.
    public init(groupID: String, images: [Data], startIndex: Int = 0) {
        self.init(groupID: groupID, pageCount: images.count, startIndex: startIndex) { index in
            images.indices.contains(index) ? images[index] : nil
        }
    }
}

/// Quelle der Begleitseiten einer Praesentation samt Name und Symbol des
/// Ansichtsmodus. Ohne Companion (`PresentationView(companion: nil)`) gibt es
/// den Modus nicht.
public struct PresentationCompanion {

    /// Anzeigename des Modus im Umschalter und Ueberschrift der Spalte
    /// (z. B. „Lösung“).
    public let title: String
    /// SF-Symbol des Modus.
    public let systemImage: String
    /// Hinweis auf Seiten ohne Begleitseiten; nil = Standardtext des Pakets.
    public let emptyMessage: String?
    private let provider: (any PresentationPage) -> CompanionPages?

    /// - Parameter pages: Begleitseiten zur uebergebenen Praesentationsseite;
    ///   nil (oder `pageCount == 0`), wenn es zu ihr keine gibt. Wird bei
    ///   jedem Seitenwechsel gerufen und sollte schnell sein (keine Bilder
    ///   dekodieren — dafuer gibt es `CompanionPages.loadImageData`).
    public init(
        title: String,
        systemImage: String,
        emptyMessage: String? = nil,
        pages: @escaping (any PresentationPage) -> CompanionPages?
    ) {
        self.title = title
        self.systemImage = systemImage
        self.emptyMessage = emptyMessage
        self.provider = pages
    }

    /// Begleitseiten zur Praesentationsseite; nil ohne Begleitseiten.
    public func pages(for page: any PresentationPage) -> CompanionPages? {
        guard let result = provider(page), result.pageCount > 0 else { return nil }
        return result
    }
}
