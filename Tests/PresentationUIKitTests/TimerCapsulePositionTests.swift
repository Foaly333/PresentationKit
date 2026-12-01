//
//  TimerCapsulePositionTests.swift
//  PresentationUIKitTests
//
//  Platzwahl der Timer-Kapsel an der Steuerleiste (S14, E16, P7): rechts
//  daneben, wenn rechts von der zentrierten Leiste Abstand (12 pt) + Kapsel +
//  Rand (16 pt) Platz haben, sonst darueber.
//

import CoreGraphics
import Foundation
import PresentationCoreKit
import Testing
@testable import PresentationUIKit

@Suite("TimerCapsulePosition Tests")
struct TimerCapsulePositionTests {

    @Test("Platzwahl nach Container-, Leisten- und Kapselbreite", arguments: [
        // iPad quer (Befund P7): rechts frei (1376 − 685) / 2 = 345,5 → daneben.
        (1376.0, 685.0, 125.0, TimerCapsulePosition.beside),
        // iPad hoch, Leiste bis ca. 83 % der Breite: frei 174,5 ≥ 153 → daneben.
        (1032.0, 683.0, 125.0, .beside),
        // Genau passend: frei 153 = 12 + 125 + 16 → daneben.
        (1000.0, 694.0, 125.0, .beside),
        // Ein Punkt zu wenig → darueber.
        (1000.0, 696.0, 125.0, .above),
        // iPhone hoch: Leiste fast so breit wie der Bildschirm → darueber.
        (402.0, 380.0, 125.0, .above),
        // Breitere Kapsel ab einer Stunde (h:mm:ss) braucht mehr Platz.
        (1000.0, 694.0, 160.0, .above),
    ])
    func position(container: Double, toolbar: Double, capsule: Double, expected: TimerCapsulePosition) {
        let result = TimerCapsulePosition.position(
            containerWidth: CGFloat(container),
            toolbarWidth: CGFloat(toolbar),
            capsuleWidth: CGFloat(capsule)
        )
        #expect(result == expected)
    }

    @Test("Noch ungemessene Kapsel zaehlt mit der Schaetzbreite")
    func unmeasuredCapsuleUsesEstimate() {
        let estimate = TimerCapsulePosition.estimatedCapsuleWidth
        let needed = TimerCapsulePosition.spacing + estimate + TimerCapsulePosition.margin
        // Frei genau `needed` → daneben; ein Punkt weniger → darueber.
        #expect(TimerCapsulePosition.position(
            containerWidth: 800 + 2 * needed, toolbarWidth: 800, capsuleWidth: 0) == .beside)
        #expect(TimerCapsulePosition.position(
            containerWidth: 800 + 2 * needed - 2, toolbarWidth: 800, capsuleWidth: 0) == .above)
    }
}

/// Gemeinsame Zeitquelle der Timer-Anzeigen: Restzeit zum Datum des Takts,
/// damit Countdown, Kapsel und Bedienung dieselbe Sekunde zeigen.
@Suite("TimerTick Tests")
struct TimerTickTests {

    private let start = Date(timeIntervalSinceReferenceDate: 1_000)

    @Test("Laufend: Restzeit zum uebergebenen Datum, nicht zur Uhr des Timers")
    func runningUsesGivenDate() {
        let timer = SessionTimer(now: { start })
        timer.start(duration: 300)
        let tick = start.addingTimeInterval(13)
        #expect(TimerTick.remaining(of: timer, at: tick) == 287)
        #expect(SessionTimer.text(forRemaining: 287) == "4:47")
    }

    @Test("Pausiert: eingefrorene Restzeit unabhaengig vom Datum")
    func pausedIgnoresDate() {
        var clock = start
        let timer = SessionTimer(now: { clock })
        timer.start(duration: 120)
        clock = start.addingTimeInterval(30)
        timer.pause()
        #expect(TimerTick.remaining(of: timer, at: start.addingTimeInterval(500)) == 90)
    }

    @Test("Abgelaufen klemmt bei null, ohne Timer nil")
    func expiredAndNone() {
        let timer = SessionTimer(now: { start })
        #expect(TimerTick.remaining(of: timer, at: start) == nil)
        timer.start(duration: 10)
        #expect(TimerTick.remaining(of: timer, at: start.addingTimeInterval(60)) == 0)
    }
}
