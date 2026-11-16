//
//  ExternalDisplayController.swift
//  PresentationUIKit
//
//  Anbindung des externen Displays (Beamer) mit zwei Wegen, von denen je
//  Laufzeit genau einer aktiv ist:
//
//  - iOS 27+: Scene-Accessory (`ExternalDisplayAccessory.swift`). Ein
//    unsichtbarer View-Controller in `PresentationView` registriert den
//    Accessory; das System verbindet die Beamer-Scene und ruft
//    `ExternalDisplaySceneDelegate`, der die Spiegelansicht einhaengt.
//  - iOS 26 (Fallback): Das System erzeugt die Scene mit der Rolle
//    `.windowExternalDisplayNonInteractive` selbst; dieser Controller sucht sie
//    in `connectedScenes` und haengt ein `UIWindow` mit der Spiegelansicht
//    (`PresentationMirrorView`) hinein – auch wenn der Beamer erst waehrend der
//    laufenden Praesentation angeschlossen wird.
//
//  Ohne externes Display passiert nichts (Fallback: Vollbild auf dem Geraet,
//  siehe `PresentationView`).
//

import UIKit
import SwiftUI

final class ExternalDisplayController {

    private var window: UIWindow?
    private var viewModel: PresentationViewModel?
    private var observers: [NSObjectProtocol] = []

    // Accessory-Weg (iOS 27+). Typen ohne Verfuegbarkeitsannotation, weil
    // gespeicherte Properties nicht `@available` sein koennen.
    /// Sitzung der laufenden Praesentation (`userInfo` des Accessorys).
    private var accessorySession: ExternalDisplaySession?
    /// View-Controller, an dem der Accessory registriert wird bzw. ist.
    private weak var accessoryHost: UIViewController?
    /// `UISceneAccessoryRegistration` der aktiven Registrierung.
    private var accessoryRegistration: AnyObject?

    /// Startet die Spiegelung. Ab iOS 27 uebernimmt der Scene-Accessory; sonst
    /// wird ein bereits vorhandenes externes Display sofort verbunden und
    /// spaeteres An-/Abstecken beobachtet.
    func start(viewModel: PresentationViewModel) {
        self.viewModel = viewModel
        if #available(iOS 27, *) {
            accessorySession?.invalidate()
            accessorySession = ExternalDisplaySession(viewModel: viewModel)
            registerAccessoryIfPossible()
            return
        }
        connectExternalSceneIfPresent()

        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: UIScene.didActivateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            // Notification-Callbacks sind nonisolated – zurueck auf den MainActor.
            Task { @MainActor in self?.connectExternalSceneIfPresent() }
        })
        observers.append(center.addObserver(
            forName: UIScene.didDisconnectNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let scene = notification.object as? UIWindowScene
            Task { @MainActor in self?.disconnectIfDetached(scene: scene) }
        })
    }

    /// Beendet die Spiegelung und gibt das Fenster frei. Meldet dem ViewModel
    /// in jedem Fall `connected: false` — unabhaengig davon, ob und wann das
    /// System `sceneDidDisconnect` liefert.
    func end() {
        if #available(iOS 27, *) {
            unregisterAccessory()
        }
        accessorySession?.invalidate()
        accessorySession = nil
        for entry in observers {
            NotificationCenter.default.removeObserver(entry)
        }
        observers.removeAll()
        window?.isHidden = true
        window = nil
        viewModel?.reportExternalDisplay(connected: false)
        viewModel = nil
    }

    // MARK: - Accessory (iOS 27+)

    /// Vom Accessory-View-Controller aus `viewDidAppear` gemeldet.
    @available(iOS 27, *)
    func attachAccessoryHost(_ host: UIViewController) {
        if let current = accessoryHost, current !== host {
            unregisterAccessory()
        }
        accessoryHost = host
        registerAccessoryIfPossible()
    }

    /// Vom Accessory-View-Controller beim Abbau gemeldet.
    @available(iOS 27, *)
    func detachAccessoryHost(_ host: UIViewController) {
        guard accessoryHost === host else { return }
        unregisterAccessory()
        accessoryHost = nil
    }

    /// Registriert den Accessory, sobald Sitzung und Host-Controller vorliegen
    /// (die Reihenfolge von `onAppear` und `viewDidAppear` ist nicht fest).
    @available(iOS 27, *)
    private func registerAccessoryIfPossible() {
        guard
            accessoryRegistration == nil,
            let host = accessoryHost,
            let session = accessorySession,
            session.isActive
        else { return }

        // Ohne Namen und Rolle: Die Rolle setzt das System, ein Info.plist-
        // Eintrag der App wird nicht gebraucht.
        let configuration = UISceneConfiguration()
        configuration.delegateClass = ExternalDisplaySceneDelegate.self
        let accessory = UISceneAccessory.externalNonInteractive(
            sceneConfiguration: configuration,
            userInfo: session
        )
        let registration = host.registerSceneAccessory(accessory)
        registration.isEnabled = true
        accessoryRegistration = registration
    }

    @available(iOS 27, *)
    private func unregisterAccessory() {
        if let registration = accessoryRegistration as? UISceneAccessoryRegistration {
            accessoryHost?.unregisterSceneAccessory(registration)
        }
        accessoryRegistration = nil
    }

    // MARK: - Intern (iOS 26)

    private func connectExternalSceneIfPresent() {
        guard window == nil, let viewModel else { return }
        guard let scene = Self.externalScene() else { return }

        let newWindow = UIWindow(windowScene: scene)
        newWindow.rootViewController = UIHostingController(
            rootView: PresentationMirrorView(viewModel: viewModel)
        )
        newWindow.isHidden = false
        window = newWindow
        // Erst jetzt sind Freeze und Blackout sinnvoll – die Steuerleiste
        // blendet ihre Bedienelemente an diesem Flag ein.
        viewModel.reportExternalDisplay(connected: true)
    }

    private func disconnectIfDetached(scene: UIWindowScene?) {
        guard let scene, window?.windowScene === scene else { return }
        window?.isHidden = true
        window = nil
        // Setzt im ViewModel auch Freeze und Blackout zurueck.
        viewModel?.reportExternalDisplay(connected: false)
    }

    /// Sucht eine verbundene externe (nicht-interaktive) Window-Scene.
    private static func externalScene() -> UIWindowScene? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.session.role == .windowExternalDisplayNonInteractive }
    }
}
