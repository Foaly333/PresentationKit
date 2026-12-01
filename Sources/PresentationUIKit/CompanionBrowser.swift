//
//  CompanionBrowser.swift
//  PresentationUIKit
//
//  Position der Begleitspalte. Die Spalte blaettert unabhaengig von der
//  Praesentation; beim Seitenwechsel gilt eine einfache Regel:
//
//  - Andere Gruppe oder neuer Startindex → Startindex der neuen Seite.
//  - Gleiche Gruppe, gleicher Startindex und in der Gruppe selbst
//    geblaettert → Position bleibt (die Folie wechselt, die Begleitseite
//    passt weiter, der Nutzer hat bewusst weitergelesen).
//  - Gleiche Gruppe, gleicher Startindex, nicht geblaettert → Startindex
//    (gleichbedeutend mit „bleibt“).
//
//  Seiten ohne Begleitseiten blenden die Spalte nur aus; Gruppe, Position und
//  Blaetter-Merker bleiben, damit ein eingeschobenes Whiteboard die Position
//  nicht verliert.
//

/// Zustand der Begleitspalte (paketintern, rein wertbasiert).
nonisolated struct CompanionBrowser: Equatable, Sendable {

    /// Gruppe der zuletzt gezeigten Begleitseiten; nil vor der ersten.
    private(set) var groupID: String?
    /// Startindex der Praesentationsseite, mit der die Gruppe zuletzt gezeigt wurde.
    private(set) var startIndex = 0
    /// Anzahl der Begleitseiten der Gruppe.
    private(set) var pageCount = 0
    /// Aktuell gezeigte Begleitseite.
    private(set) var index = 0
    /// true, sobald der Nutzer in dieser Gruppe selbst geblaettert hat.
    private(set) var hasBrowsed = false
    /// false auf Seiten ohne Begleitseiten (Hinweis statt Bild).
    private(set) var isShowing = false

    var canGoBack: Bool { isShowing && index > 0 }
    var canGoForward: Bool { isShowing && index < pageCount - 1 }

    /// Neue Praesentationsseite mit Begleitseiten.
    mutating func show(groupID newGroup: String, pageCount newCount: Int, startIndex newStart: Int) {
        let count = max(newCount, 0)
        let start = Self.clamp(newStart, count: count)
        let keepsPosition = newGroup == groupID && hasBrowsed && start == startIndex
        groupID = newGroup
        pageCount = count
        startIndex = start
        isShowing = count > 0
        if keepsPosition {
            index = Self.clamp(index, count: count)
        } else {
            index = start
            hasBrowsed = false
        }
    }

    /// Neue Praesentationsseite ohne Begleitseiten.
    mutating func hide() {
        isShowing = false
    }

    mutating func showNext() {
        guard canGoForward else { return }
        index += 1
        hasBrowsed = true
    }

    mutating func showPrevious() {
        guard canGoBack else { return }
        index -= 1
        hasBrowsed = true
    }

    private static func clamp(_ value: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return min(max(value, 0), count - 1)
    }
}
