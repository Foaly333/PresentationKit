//
//  TimerDurationInput.swift
//  PresentationUIKit
//
//  Freie Zeiteingabe der Arbeitsphasen-Uhr: eine reine Zahl sind Minuten
//  (`7` → 7:00), mit Doppelpunkt Minuten und Sekunden (`2:30` → 2:30).
//
//  Regeln (bewusst streng, damit nichts Unerwartetes startet):
//  - Leerraum am Rand zaehlt nicht (` 12 ` → 12:00).
//  - Nur ASCII-Ziffern und hoechstens ein Doppelpunkt; alles andere ist ungueltig.
//  - Vor dem Doppelpunkt eine bis drei Ziffern (`:30` ist ungueltig).
//  - Nach dem Doppelpunkt genau zwei Ziffern von 00 bis 59: `1:75` ist
//    ungueltig, ebenso `2:3` — es bliebe offen, ob 2:03 oder 2:30 gemeint ist.
//  - Erlaubt sind 1 s bis 180 min (`0` und `0:00` sind ungueltig, `181` auch).
//

import Foundation

nonisolated enum TimerDurationInput {

    /// Kuerzeste und laengste startbare Dauer in Sekunden.
    static let allowedRange: ClosedRange<TimeInterval> = 1...(180 * 60)

    /// Dauer in Sekunden zur Eingabe; nil, wenn sie nicht den Regeln entspricht.
    static func seconds(from input: String) -> TimeInterval? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)

        let total: Int
        switch parts.count {
        case 1:
            guard let minutes = number(parts[0], maxDigits: 3) else { return nil }
            total = minutes * 60
        case 2:
            guard let minutes = number(parts[0], maxDigits: 3),
                  parts[1].count == 2,
                  let seconds = number(parts[1], maxDigits: 2),
                  seconds < 60
            else { return nil }
            total = minutes * 60 + seconds
        default:
            return nil
        }

        let duration = TimeInterval(total)
        return allowedRange.contains(duration) ? duration : nil
    }

    /// Nicht-leere Folge von ASCII-Ziffern. Die Laengengrenze verhindert
    /// Ueberlauf bei absurd langen Eingaben; Minuten haben hoechstens drei
    /// Stellen (`0007` ist damit ungueltig, die Obergrenze 180 ist dreistellig).
    private static func number(_ part: Substring, maxDigits: Int) -> Int? {
        guard !part.isEmpty, part.count <= maxDigits,
              part.allSatisfy({ $0.isASCII && $0.isNumber })
        else { return nil }
        return Int(part)
    }
}
