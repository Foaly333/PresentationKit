//
//  TimerDurationInputTests.swift
//  PresentationUIKitTests
//
//  Freie Zeiteingabe der Arbeitsphasen-Uhr (S14, E16): Minuten oder m:ss,
//  1 s bis 180 min. Regeln siehe `TimerDurationInput`.
//

import Foundation
import Testing
@testable import PresentationUIKit

@Suite("TimerDurationInput Tests")
struct TimerDurationInputTests {

    @Test("Gueltige Eingaben ergeben die Dauer in Sekunden", arguments: [
        ("7", 420.0),
        ("2:30", 150.0),
        ("0:05", 5.0),
        (" 12 ", 720.0),
        ("0:01", 1.0),
        ("180", 10_800.0),
        ("180:00", 10_800.0),
        ("90:00", 5_400.0),
        ("1:00", 60.0),
    ])
    func validInput(input: String, expected: TimeInterval) {
        #expect(TimerDurationInput.seconds(from: input) == expected)
    }

    /// `2:3` ist bewusst ungueltig: offen, ob 2:03 oder 2:30 gemeint ist.
    @Test("Ungueltige Eingaben starten nichts", arguments: [
        "1:75",     // Sekunden ueber 59
        "",         // leer
        "   ",      // nur Leerraum
        "abc",      // keine Zahl
        "0",        // unter 1 s
        "0:00",     // unter 1 s
        "181",      // ueber 180 min
        "180:01",   // ueber 180 min
        "2:3",      // Sekunden einstellig — mehrdeutig
        ":30",      // Minuten fehlen
        "2:",       // Sekunden fehlen
        "1:2:3",    // zu viele Doppelpunkte
        "-5",       // Vorzeichen
        "2.30",     // anderes Trennzeichen
        "7 min",    // Einheit
        "0007",     // mehr als drei Minutenstellen
    ])
    func invalidInput(input: String) {
        #expect(TimerDurationInput.seconds(from: input) == nil)
    }
}
