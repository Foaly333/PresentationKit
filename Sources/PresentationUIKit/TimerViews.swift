//
//  TimerViews.swift
//  PresentationUIKit
//
//  Gross sichtbarer Countdown der Arbeitsphase (nur Beamer und Vorschau-Spalte;
//  auf der Folie des Geraets steht allein die Kapsel, E17),
//  die Timer-Kapsel neben der Steuerleiste und das Bedien-Popover. Farbwechsel in den letzten 30 s
//  (orange) und 10 s (rot), bei null kurzes Pulsieren, dann Ausblenden.
//  Kein Signalton.
//

import PresentationCoreKit
import SwiftUI

/// Wrapper, der die Restzeit sekuendlich abfragt, ohne selbst State zu mutieren
/// (`TimelineView` statt tickendem `Timer`).
struct SessionTimerOverlay: View {

    let timer: SessionTimer
    /// Schriftgroesse der Ziffern (Beamer 72 pt, in der Nebenspalte der
    /// Vorschau kleiner).
    var fontSize: CGFloat = 72
    /// Am Beamer blendet der abgelaufene Countdown nach kurzer Zeit aus; in der
    /// Nebenspalte der Vorschau bleibt er stehen, bis der Timer beendet wird.
    var hidesAfterExpiry = true

    /// Wie lange der abgelaufene Timer noch pulsierend stehen bleibt.
    private static let lingerDuration: TimeInterval = 5

    var body: some View {
        TimelineView(TimerTick.schedule(for: timer)) { context in
            if let remaining = TimerTick.remaining(of: timer, at: context.date),
               isVisible(now: context.date) {
                TimerOverlayView(remaining: remaining, isPaused: timer.isPaused, fontSize: fontSize)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: timer.isActive)
    }

    /// Nach Ablauf bleibt der Countdown kurz pulsierend stehen und blendet dann aus.
    private func isVisible(now: Date) -> Bool {
        guard hidesAfterExpiry, let end = timer.endDate else { return true }  // laufend oder pausiert
        return now.timeIntervalSince(end) < Self.lingerDuration
    }
}

struct TimerOverlayView: View {

    let remaining: TimeInterval
    let isPaused: Bool
    var fontSize: CGFloat = 72

    @State private var isPulsing = false

    private var seconds: Int { Int(remaining.rounded(.up)) }

    private var color: Color { TimerUrgency(remainingSeconds: seconds).color(normal: .white) }

    private var text: String { SessionTimer.text(forRemaining: remaining) }

    var body: some View {
        HStack(spacing: 10) {
            if isPaused {
                Image(systemName: "pause.fill")
                    .font(.system(size: fontSize * 0.39, weight: .semibold))
            }
            Text(text)
                .font(.system(size: fontSize, weight: .bold, design: .rounded))
                .monospacedDigit()
        }
        .foregroundStyle(color)
        .padding(.horizontal, fontSize / 2)
        .padding(.vertical, fontSize / 4)
        // Deckender Grund: auch auf weisser Folie bleiben die Ziffern lesbar.
        .background(TimerUrgency.capsuleBackground, in: Capsule())
        .overlay(Capsule().strokeBorder(color.opacity(0.6), lineWidth: 2))
        .scaleEffect(isPulsing ? 1.08 : 1)
        .animation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true), value: isPulsing)
        .onChange(of: seconds == 0, initial: true) { _, expired in
            isPulsing = expired
        }
        .accessibilityIdentifier("praesentation.timer.overlay")
        .accessibilityLabel(Text(localized("Verbleibende Zeit \(text)")))
    }
}

/// Dringlichkeitsstufe der Restzeit — gemeinsame Farbschwellen aller
/// Timer-Anzeigen (grosser Countdown, Kapsel, Bedienung): orange in den
/// letzten 30 s, rot in den letzten 10 s.
enum TimerUrgency {
    case normal, warning, critical

    init(remainingSeconds: Int) {
        if remainingSeconds <= 10 {
            self = .critical
        } else if remainingSeconds <= 30 {
            self = .warning
        } else {
            self = .normal
        }
    }

    init(remaining: TimeInterval) {
        self.init(remainingSeconds: Int(remaining.rounded(.up)))
    }

    /// Farbe der Ziffern; `normal` ist die Grundfarbe des jeweiligen Grundes
    /// (weiss auf dunkler Kapsel, `.primary` im Popover).
    func color(normal: Color) -> Color {
        switch self {
        case .normal: normal
        case .warning: .orange
        case .critical: .red
        }
    }

    /// Deckender dunkler Grund der Timer-Kapseln (kein Material, das helle
    /// Folien durchscheinen laesst).
    static let capsuleBackground = Color(white: 0.08)
}

/// Gemeinsamer Sekundentakt aller Timer-Anzeigen. Grosser Countdown, Kapsel
/// und Bedienung liefen zuvor je auf `.periodic(from: .now, by: 1)` mit dem
/// eigenen Erscheinungszeitpunkt als Phase und lasen die Restzeit per
/// `timer.remaining` (Uhrzeit beim Auswerten) — dadurch zeigten sie bis zu
/// einer Sekunde lang verschiedene Werte. Jetzt ticken alle auf ganzen Sekunden
/// vor dem Zielzeitpunkt und rechnen mit dem Datum des Takts.
enum TimerTick {

    /// Takt, dessen Eintraege auf `endDate - n s` fallen; die Restzeit ist zu
    /// jedem Eintrag eine ganze Zahl. Ohne laufenden Timer (pausiert, beendet)
    /// genuegt irgendein Sekundentakt.
    static func schedule(for timer: SessionTimer) -> PeriodicTimelineSchedule {
        guard let end = timer.endDate else { return .periodic(from: .now, by: 1) }
        // Anker ganze Sekunden vor dem Ziel und sicher in der Vergangenheit.
        let lead = max(0, end.timeIntervalSinceNow).rounded(.up) + 1
        return .periodic(from: end.addingTimeInterval(-lead), by: 1)
    }

    /// Restzeit zum Datum des Takts (nicht zur Uhrzeit beim Auswerten);
    /// nil ohne gesetzten Timer.
    static func remaining(of timer: SessionTimer, at date: Date) -> TimeInterval? {
        if let paused = timer.pausedRemaining { return max(0, paused) }
        guard let end = timer.endDate else { return nil }
        return max(0, end.timeIntervalSince(date))
    }
}

/// Laufender (auch pausierter oder abgelaufener) Timer als eigene Kapsel
/// neben der Steuerleiste. Feste Mindestbreite, damit die Kapsel beim Zaehlen
/// nicht zuckt; ein Tipp oeffnet dieselbe Bedienung wie das Timer-Symbol.
struct TimerCapsuleView: View {

    let timer: SessionTimer

    @State private var showsControls = false

    var body: some View {
        Button {
            showsControls = true
        } label: {
            TimelineView(TimerTick.schedule(for: timer)) { context in
                capsule(remaining: TimerTick.remaining(of: timer, at: context.date) ?? 0)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("praesentation.timer.kapsel")
        .accessibilityLabel(Text(localized("Arbeitsphasen-Timer")))
        .accessibilityValue(Text(timer.remainingText ?? ""))
        .popover(isPresented: $showsControls) {
            TimerPopoverView(timer: timer) {
                showsControls = false
            }
            .presentationCompactAdaptation(.popover)
        }
    }

    private func capsule(remaining: TimeInterval) -> some View {
        let color = TimerUrgency(remaining: remaining).color(normal: .white)
        // Platzhalter mit der breitesten Ziffernfolge des Formats haelt die
        // Breite fest (ab einer Stunde `h:mm:ss`).
        let placeholder = remaining > 3599 ? "0:00:00" : "00:00"
        return HStack(spacing: 8) {
            Image(systemName: timer.isPaused ? "pause.fill" : "timer")
                .font(.title3.weight(.semibold))
            ZStack(alignment: .trailing) {
                Text(placeholder).hidden()
                Text(SessionTimer.text(forRemaining: remaining))
            }
            .font(.title2.weight(.semibold))
            .monospacedDigit()
            .lineLimit(1)
        }
        .fixedSize()
        .foregroundStyle(color)
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(TimerUrgency.capsuleBackground, in: Capsule())
        .overlay(Capsule().strokeBorder(color.opacity(0.6), lineWidth: 1.5))
        .contentShape(Capsule())
    }
}


/// Bedienung der Arbeitsphasen-Uhr aus der Steuerleiste bzw. der Timer-Kapsel.
/// Ohne laufenden Timer: Vorschlaege 5/10/15 min (Start mit einem Tipp) und
/// freie Eingabe (`7` oder `2:30`, siehe `TimerDurationInput`). Mit laufendem
/// Timer: Pause/Fortsetzen, +1 min, Beenden. Abgelaufen: Neustart ueber die
/// Vorschlaege oder Beenden (Pause ergaebe bei 0:00 keinen Sinn).
///
/// Der Inhalt setzt Farbschema, Grund, Schrift-, Vordergrund- und Akzentfarbe
/// sowie Beschriftungs- und Schaltflaechenstil an der Wurzel selbst: Aus der
/// Steuerleiste geoeffnet erbte er deren weisse Schrift
/// (`.foregroundStyle(.white)`); `.foregroundStyle(.primary)` half nicht, denn
/// das ist die *primaere Stufe des geerbten Stils*, also wieder Weiss (P8).
/// Der Grund ist deckend weiss — das Glas-Popover nahm ueber dunkler Spalte
/// sonst einen grauen Ton an.
struct TimerPopoverView: View {

    let timer: SessionTimer
    let close: () -> Void

    /// Freie Eingabe (Minuten oder m:ss).
    @State private var durationText = ""

    private static let presets = [5, 10, 15]

    private var parsedDuration: TimeInterval? {
        TimerDurationInput.seconds(from: durationText)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(localized("Arbeitsphase"))
                .font(.headline)

            if timer.isActive {
                activeControls
            } else {
                startControls
            }
        }
        .padding(20)
        .frame(minWidth: 280)
        .font(.body)
        .labelStyle(.titleAndIcon)
        .buttonStyle(.bordered)
        .foregroundStyle(Color.primary)
        .tint(Color.accentColor)
        .environment(\.colorScheme, .light)
        .presentationBackground(Color.white)
    }

    // MARK: - Start

    private var presetButtons: some View {
        HStack(spacing: 10) {
            ForEach(Self.presets, id: \.self) { value in
                Button(localized("\(value) min")) {
                    start(duration: TimeInterval(value * 60))
                }
                .buttonStyle(.borderedProminent)
                .foregroundStyle(Color.white)
                .accessibilityIdentifier("praesentation.timer.preset.\(value)")
            }
        }
    }

    private var startControls: some View {
        VStack(alignment: .leading, spacing: 16) {
            presetButtons

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    TextField(localized("Minuten oder m:ss"), text: $durationText)
                        .keyboardType(.numbersAndPunctuation)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .monospacedDigit()
                        .submitLabel(.go)
                        .onSubmit(startFromInput)
                        .accessibilityIdentifier("praesentation.timer.eingabe")

                    Button(action: startFromInput) {
                        Label(localized("Starten"), systemImage: "play.fill")
                    }
                    .foregroundStyle(Color.accentColor)
                    .disabled(parsedDuration == nil)
                    .accessibilityIdentifier("praesentation.timer.starten")
                }

                Text(localized("1 s bis 180 min, z. B. 7 oder 2:30"))
                    .font(.caption)
                    .foregroundStyle(isInputInvalid ? Color.red : Color.secondary)
                    .accessibilityIdentifier("praesentation.timer.eingabe.hinweis")
            }
        }
    }

    /// Ungueltig erst, wenn etwas eingegeben ist — das leere Feld ist kein Fehler.
    private var isInputInvalid: Bool {
        !durationText.trimmingCharacters(in: .whitespaces).isEmpty && parsedDuration == nil
    }

    private func startFromInput() {
        guard let duration = parsedDuration else { return }
        start(duration: duration)
    }

    // MARK: - Laufend, pausiert, abgelaufen

    /// Im selben Takt wie Kapsel und Countdown neu ausgewertet — auch der
    /// Wechsel zu „abgelaufen“ erscheint so ohne Neuoeffnen.
    private var activeControls: some View {
        TimelineView(TimerTick.schedule(for: timer)) { context in
            let remaining = TimerTick.remaining(of: timer, at: context.date) ?? 0
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    if timer.isPaused {
                        Image(systemName: "pause.fill")
                            .font(.title2.weight(.semibold))
                    }
                    Text(SessionTimer.text(forRemaining: remaining))
                        .font(.system(size: 40, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
                .foregroundStyle(TimerUrgency(remaining: remaining).color(normal: .primary))
                .accessibilityIdentifier("praesentation.timer.restzeit")

                if remaining <= 0 {
                    Text(localized("Neu starten"))
                        .font(.subheadline)
                        .foregroundStyle(Color.secondary)
                    presetButtons
                } else {
                    runningButtons
                }

                Button(role: .destructive) {
                    timer.end()
                    close()
                } label: {
                    Label(localized("Beenden"), systemImage: "stop.fill")
                        .frame(maxWidth: .infinity)
                }
                .foregroundStyle(Color.red)
                .tint(Color.red)
                .accessibilityIdentifier("praesentation.timer.beenden")
            }
        }
    }

    private var runningButtons: some View {
        HStack(spacing: 12) {
            Button {
                if timer.isPaused { timer.resume() } else { timer.pause() }
            } label: {
                Label(timer.isPaused ? localized("Fortsetzen") : localized("Pause"),
                      systemImage: timer.isPaused ? "play.fill" : "pause.fill")
            }
            .accessibilityIdentifier("praesentation.timer.pause")

            Button {
                timer.extend(by: 60)
            } label: {
                Label(localized("+1 min"), systemImage: "plus")
            }
            .accessibilityIdentifier("praesentation.timer.plusEins")
        }
        .foregroundStyle(Color.accentColor)
    }

    /// Erst schliessen, dann starten: Der Start veraendert die Leiste (Kapsel
    /// erscheint); geschieht das, waehrend das Popover noch steht, wartet die
    /// sichtbare Aenderung auf dessen Abbau.
    private func start(duration: TimeInterval) {
        close()
        timer.start(duration: duration)
    }
}

// MARK: - Platz der Kapsel

/// Wo die Timer-Kapsel an der Steuerleiste sitzt.
enum TimerCapsulePosition: Equatable {
    /// Rechts neben der Leiste, vertikal mittig.
    case beside
    /// Ueber der Leiste, rechtsbuendig mit deren Hinterkante.
    case above

    /// Abstand Leiste ↔ Kapsel.
    static let spacing: CGFloat = 12
    /// Mindestrand zwischen Kapsel und Bildschirmkante.
    static let margin: CGFloat = 16
    /// Annahme fuer die Kapselbreite, solange sie noch nicht gemessen ist
    /// (`mm:ss` mit Symbol, ca. 125 pt).
    static let estimatedCapsuleWidth: CGFloat = 130

    /// Platzwahl als reine Funktion. Die Leiste steht waagrecht zentriert im
    /// Container; rechts von ihr bleiben `(container − leiste) / 2`. Daneben
    /// passt die Kapsel, wenn dort Abstand + Kapsel + Rand Platz haben;
    /// sonst kommt sie darueber. Eine noch ungemessene Kapsel (0) zaehlt mit
    /// der Schaetzbreite.
    static func position(
        containerWidth: CGFloat,
        toolbarWidth: CGFloat,
        capsuleWidth: CGFloat
    ) -> TimerCapsulePosition {
        let capsule = capsuleWidth > 0 ? capsuleWidth : estimatedCapsuleWidth
        let freeTrailing = (containerWidth - toolbarWidth) / 2
        return freeTrailing >= spacing + capsule + margin ? .beside : .above
    }
}

/// Timer-Kapsel samt Breitenmessung fuer die Platzwahl neben bzw. ueber der
/// Steuerleiste.
struct TimerCapsuleSlot: View {

    let timer: SessionTimer
    let onWidthChange: (CGFloat) -> Void

    var body: some View {
        TimerCapsuleView(timer: timer)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                onWidthChange(width)
            }
    }
}

/// Setzt die Timer-Kapsel an die Steuerleiste, ohne deren Layout zu
/// beeinflussen (Overlay statt Stapel). Die Leiste bleibt so zentriert und
/// springt beim Starten und Stoppen nicht.
///
/// Geometrie: Am Ankerpunkt der Leiste (Hinterkante mittig bzw. obere
/// Hinterecke) sitzt ein Rahmen der Groesse null. Die Kapsel haengt mit
/// `fixedSize` als dessen Overlay daran und ragt nach aussen ueber ihn hinaus:
/// - daneben: Vorderkante der Kapsel = Hinterkante der Leiste + 12 pt,
///   vertikal mittig;
/// - darueber: Hinterkante der Kapsel = Hinterkante der Leiste,
///   Unterkante = Oberkante der Leiste − 12 pt.
/// In keinem Fall liegt ein Punkt der Kapsel innerhalb der Leiste, deren
/// Knoepfe bleiben frei. Die fruehere Fassung verschob die Kapsel per
/// `alignmentGuide` — im Overlay griff der Guide nicht, die Kapsel sass
/// rechtsbuendig *auf* der Leiste (P7).
struct TimerCapsulePlacement: ViewModifier {

    let capsule: TimerCapsuleSlot?
    let position: TimerCapsulePosition

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .trailing) {
                if position == .beside, let capsule {
                    anchor(capsule, alignment: .leading, gap: .leading)
                }
            }
            .overlay(alignment: .topTrailing) {
                if position == .above, let capsule {
                    anchor(capsule, alignment: .bottomTrailing, gap: .bottom)
                }
            }
    }

    /// Nullgrosser Anker; die Kapsel samt Abstand (`gap`, zur Leiste hin)
    /// richtet `alignment` an ihm aus und ragt von ihm weg nach aussen.
    private func anchor(_ capsule: TimerCapsuleSlot, alignment: Alignment, gap: Edge.Set) -> some View {
        Color.clear
            .frame(width: 0, height: 0)
            .overlay(alignment: alignment) {
                capsule
                    .fixedSize()
                    .padding(gap, TimerCapsulePosition.spacing)
            }
    }
}
