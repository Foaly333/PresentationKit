//
//  PresentationToolbar.swift
//  PresentationUIKit
//
//  Steuerleiste des Praesentationsmodus in drei Zonen: links Sitzung, Mitte
//  Navigation, rechts Werkzeuge und Ausgabe. Zoom-Schaltflaeche (nur bei Zoom)
//  und Umschalter der Ansichtsmodi sitzen vorn in der rechten Zone. Das
//  Beamer-Menue (Freeze/Blackout)
//  erscheint nur bei verbundenem externem Display; die uebrigen Werkzeuge
//  schaltet die `PresentationConfiguration`. Der `accessory`-Slot nimmt
//  App-Chrome auf, ohne dass in die Leiste hineingepatcht werden muss.
//

import PresentationCoreKit
import SwiftUI

struct PresentationToolbar: View {

    let viewModel: PresentationViewModel
    let configuration: PresentationConfiguration
    let end: () -> Void
    let insertWhiteboard: () -> Void
    /// Wirksamer Ansichtsmodus (bei kompakter Breite immer Vollbild).
    let layout: PresenterLayout
    /// Umschalter der Ansichtsmodi (nur bei regulaerer Breite und
    /// eingeschalteten Modi).
    let showsLayoutMenu: Bool
    /// App-Chrome-Slot (rechte Zone); nil = kein Zusatz.
    let accessory: AnyView?

    @State private var showsClearDialog = false
    @State private var showsTimerPopover = false
    @State private var showsAgendaPopover = false

    var body: some View {
        HStack(spacing: 0) {
            sessionZone
            divider
            navigationZone
            divider
            toolsZone
        }
        .font(.title2)
        .labelStyle(.iconOnly)
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.black.opacity(0.6), in: Capsule())
    }

    private var divider: some View {
        Divider()
            .frame(height: 24)
            .overlay(.white.opacity(0.3))
            .padding(.horizontal, 14)
    }

    // MARK: - Links · Sitzung

    private var sessionZone: some View {
        HStack(spacing: 18) {
            Button {
                end()
            } label: {
                Image(systemName: "xmark.circle.fill")
            }
            .accessibilityIdentifier("praesentation.beenden")

            Button {
                viewModel.isSidebarVisible.toggle()
            } label: {
                Image(systemName: "sidebar.left")
                    .foregroundStyle(viewModel.isSidebarVisible ? Color.accentColor : .white)
            }
            .accessibilityIdentifier("praesentation.seitenleiste.toggle")
            .accessibilityLabel(Text(localized("Seitenleiste")))

            if configuration.showsAgenda, viewModel.hasAgenda {
                agendaChip
            }

            if !viewModel.isPersistent {
                Label(localized("Ohne Speicherung"), systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .labelStyle(.titleAndIcon)
            }
        }
    }

    // MARK: - Mitte · Navigation

    private var navigationZone: some View {
        HStack(spacing: 18) {
            Button {
                viewModel.showPreviousPage()
            } label: {
                Image(systemName: "chevron.left")
            }
            .disabled(!viewModel.canGoBack)
            .accessibilityIdentifier("praesentation.zurueck")

            // Tipp auf die Seitenanzeige oeffnet das Grid-Overlay.
            Button {
                viewModel.showsPageGrid = true
            } label: {
                Text(viewModel.pageLabel)
                    .monospacedDigit()
            }
            .disabled(!configuration.showsPageGrid)
            .accessibilityIdentifier("praesentation.seitenanzeige")
            .accessibilityLabel(Text(localized("Seite \(viewModel.pageLabel), Seitenübersicht öffnen")))

            Button {
                viewModel.showNextPage()
            } label: {
                Image(systemName: "chevron.right")
            }
            .disabled(!viewModel.canGoForward)
            .accessibilityIdentifier("praesentation.weiter")
        }
    }

    // MARK: - Rechts · Werkzeuge und Ausgabe

    private var toolsZone: some View {
        HStack(spacing: 18) {
            if viewModel.pageZoom.isZoomed {
                zoomResetButton
            }

            if showsLayoutMenu {
                layoutMenu
            }

            if configuration.showsLaserPointer {
                Button {
                    viewModel.setLaserPointer(active: !viewModel.isLaserPointerActive)
                } label: {
                    Image(systemName: "dot.circle.and.hand.point.up.left.fill")
                        .foregroundStyle(viewModel.isLaserPointerActive ? Color.red : .white)
                }
                .accessibilityIdentifier("praesentation.laserpointer")
                .accessibilityLabel(Text(localized("Laserpointer")))
            }

            if configuration.allowsWhiteboardPages {
                Button {
                    insertWhiteboard()
                } label: {
                    Label(localized("Whiteboard"), systemImage: "plus.rectangle.on.rectangle")
                }
                .accessibilityIdentifier("praesentation.whiteboard")
            }

            clearButton

            // In der Regie steht die Phase dauerhaft in der Spalte.
            if viewModel.currentPageContext != nil, layout != .director {
                pageContextButton
            }

            if configuration.showsTimer {
                timerButton
            }

            if configuration.showsExternalDisplayControls, viewModel.isExternalDisplayConnected {
                displayMenu
            }

            if let accessory {
                accessory
            }

            Button {
                viewModel.isToolbarCollapsed = true
            } label: {
                Image(systemName: "chevron.down.circle")
            }
            .accessibilityIdentifier("praesentation.steuerleiste.einklappen")
            .accessibilityLabel(Text(localized("Steuerleiste einklappen")))
        }
    }

    // MARK: - Ansichtsmodus und Zoom

    /// Menue der Ansichtsmodi; das Symbol zeigt den aktiven Modus.
    private var layoutMenu: some View {
        Menu {
            ForEach(viewModel.availablePresenterLayouts) { option in
                Button {
                    viewModel.selectPresenterLayout(option)
                } label: {
                    Label(viewModel.title(for: option),
                          systemImage: option == layout ? "checkmark" : viewModel.systemImage(for: option))
                }
                .accessibilityIdentifier("praesentation.ansichtsmodus.\(option.identifierSuffix)")
            }
        } label: {
            Image(systemName: viewModel.systemImage(for: layout))
        }
        .accessibilityIdentifier("praesentation.ansichtsmodus")
        .accessibilityLabel(Text(localized("Ansicht")))
        .accessibilityValue(Text(viewModel.title(for: layout)))
    }

    /// Zeigt den Zoomfaktor; Tipp stellt 100 % wieder her.
    private var zoomResetButton: some View {
        Button {
            viewModel.resetZoom()
        } label: {
            // Einzeilig mit fester Breite: Platzhalter ist der breiteste Wert
            // (500 %), die Leiste springt beim Zoomen nicht und bricht nie um.
            HStack(spacing: 6) {
                Image(systemName: "minus.magnifyingglass")
                ZStack(alignment: .trailing) {
                    Text(Self.zoomText(PageZoom.maximumScale))
                        .hidden()
                    Text(Self.zoomText(viewModel.pageZoom.scale))
                }
                .lineLimit(1)
                .monospacedDigit()
            }
            .font(.title3)
            .fixedSize()
        }
        .accessibilityIdentifier("praesentation.zoom.zuruecksetzen")
        .accessibilityLabel(Text(localized("Zoom zurücksetzen")))
        .accessibilityValue(Text(Self.zoomText(viewModel.pageZoom.scale)))
    }

    private static func zoomText(_ scale: CGFloat) -> String {
        Double(scale).formatted(.percent.precision(.fractionLength(0)))
    }

    // MARK: - Agenda-Chip

    /// Dauerhaft mitlaufender Soll-Chip; Tipp oeffnet das Agenda-Popover.
    /// Der 10-Sekunden-Takt haelt die Minutenangabe aktuell, ohne die Leiste
    /// im Sekundentakt neu zu bauen.
    private var agendaChip: some View {
        TimelineView(.periodic(from: .now, by: 10)) { context in
            Button {
                showsAgendaPopover = true
            } label: {
                Label(chipText(now: context.date), systemImage: "clock")
                    .font(.caption)
                    .labelStyle(.titleAndIcon)
            }
        }
        .accessibilityIdentifier("praesentation.phasenchip")
        .accessibilityLabel(Text(localized("Soll-Abschnitt laut Agenda")))
        .popover(isPresented: $showsAgendaPopover) {
            AgendaPopoverView(viewModel: viewModel)
                .presentationCompactAdaptation(.popover)
        }
    }

    private func chipText(now: Date) -> String {
        guard let status = viewModel.agendaStatus(now: now) else { return localized("Agenda") }
        switch status.state {
        case .beforeSession(let minutes):
            return localized("Beginn in \(minutes) min")
        case .item(let index, let remaining):
            let title = status.windows.indices.contains(index)
                ? status.windows[index].item.title : localized("Abschnitt \(index + 1)")
            return localized("\(title) · noch \(remaining) min")
        case .pause(let next):
            if let next, status.windows.indices.contains(next) {
                return localized("Pause · dann \(status.windows[next].item.title)")
            }
            return localized("Pause")
        case .overrun(let minutes):
            return localized("Plan +\(minutes) min")
        case .afterSession:
            return localized("Sitzung beendet")
        }
    }

    /// Blendet die Kontext-Karte zum aktuellen Material ein/aus.
    private var pageContextButton: some View {
        Button {
            viewModel.showsPageContext.toggle()
        } label: {
            Image(systemName: "note.text")
                .foregroundStyle(viewModel.showsPageContext ? Color.accentColor : .white)
        }
        .accessibilityIdentifier("praesentation.phasenbeschreibung")
        .accessibilityLabel(Text(localized("Abschnittsbeschreibung")))
    }

    private var clearButton: some View {
        Button {
            showsClearDialog = true
        } label: {
            Label(localized("Annotationen löschen"), systemImage: "eraser.line.dashed")
        }
        .disabled(viewModel.currentDrawing.strokes.isEmpty)
        .accessibilityIdentifier("praesentation.zuruecksetzen")
        .confirmationDialog(
            localized("Annotationen dieser Seite löschen?"),
            isPresented: $showsClearDialog,
            titleVisibility: .visible
        ) {
            Button(localized("Löschen"), role: .destructive) {
                viewModel.clearCurrentDrawing()
            }
            Button(localized("Abbrechen"), role: .cancel) { }
        }
    }

    private var timerButton: some View {
        // Nur das Symbol mit fester Breite: Die Restzeit steht in der eigenen
        // Kapsel neben der Leiste (`TimerCapsuleView`), die Leiste aendert
        // beim Starten und Stoppen weder Breite noch Lage.
        Button {
            showsTimerPopover = true
        } label: {
            Image(systemName: "timer")
                .foregroundStyle(viewModel.sessionTimer.isActive ? Color.accentColor : .white)
        }
        .accessibilityIdentifier("praesentation.timer")
        .accessibilityLabel(Text(localized("Arbeitsphasen-Timer")))
        .popover(isPresented: $showsTimerPopover) {
            TimerPopoverView(timer: viewModel.sessionTimer) {
                showsTimerPopover = false
            }
            .presentationCompactAdaptation(.popover)
        }
    }

    /// Buendelt Freeze und Blackout; ohne Beamer entfaellt das Menue vollstaendig.
    private var displayMenu: some View {
        Menu {
            Button {
                viewModel.setFrozen(!viewModel.isFrozen)
            } label: {
                Label(viewModel.isFrozen ? localized("Freigeben") : localized("Einfrieren"),
                      systemImage: "pause.rectangle")
            }
            Button {
                viewModel.setBlackout(!viewModel.isBlackout)
            } label: {
                Label(viewModel.isBlackout ? localized("Blackout aus") : localized("Blackout"),
                      systemImage: "rectangle.slash")
            }
        } label: {
            Image(systemName: "tv")
                .foregroundStyle(viewModel.isFrozen || viewModel.isBlackout
                                 ? Color.orange : .white)
        }
        .accessibilityIdentifier("praesentation.beamermenue")
        .accessibilityLabel(Text(localized("Beamer")))
    }
}
