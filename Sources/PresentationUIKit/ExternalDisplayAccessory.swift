//
//  ExternalDisplayAccessory.swift
//  PresentationUIKit
//
//  Beamer-Anbindung ab iOS 27 ueber einen Scene-Accessory. Apps, die mit dem
//  iOS-27-SDK gebaut sind, bekommen die Scene mit der Rolle
//  `.windowExternalDisplayNonInteractive` nicht mehr automatisch; das System
//  verbindet sie nur, solange ein View-Controller einen Accessory
//  `UISceneAccessory.externalNonInteractive(...)` registriert hat.
//
//  Bausteine:
//  - `ExternalDisplaySession`: Kontext einer laufenden Praesentation; reist als
//    `userInfo` des Accessorys zum Scene-Delegate (kein Singleton).
//  - `ExternalDisplaySceneDelegate`: haengt das Spiegel-Fenster in die Scene.
//  - `ExternalDisplayAccessoryView`: unsichtbarer Anker in `PresentationView`,
//    dessen View-Controller den Accessory registriert.
//
//  Die einbindende App braucht dafuer weder AppDelegate noch Info.plist-Eintrag.
//

import SwiftUI
import UIKit

/// Kontext einer laufenden Praesentation fuer den Beamer-Ausgang.
/// Wird beim Ende deaktiviert, damit eine verspaetet eintreffende Scene weder
/// ein Fenster einhaengt noch in ein beendetes ViewModel meldet.
final class ExternalDisplaySession {

    private(set) weak var viewModel: PresentationViewModel?
    private(set) var isActive = true
    /// Fenster, das der Scene-Delegate gerade zeigt (nil = kein Beamer).
    private weak var window: UIWindow?

    init(viewModel: PresentationViewModel) {
        self.viewModel = viewModel
    }

    /// Vom Scene-Delegate nach dem Einhaengen des Fensters gemeldet.
    func didConnect(window: UIWindow) {
        guard isActive else { return }
        self.window = window
        viewModel?.reportExternalDisplay(connected: true)
    }

    /// Vom Scene-Delegate beim Trennen der Scene gemeldet.
    func didDisconnect(window: UIWindow?) {
        guard isActive, window == nil || self.window === window else { return }
        self.window = nil
        viewModel?.reportExternalDisplay(connected: false)
    }

    /// Beendet die Sitzung sofort: Fenster ausblenden, Trennung melden. Ein
    /// spaeteres `sceneDidDisconnect` laeuft danach ins Leere.
    func invalidate() {
        guard isActive else { return }
        isActive = false
        window?.isHidden = true
        window = nil
        viewModel?.reportExternalDisplay(connected: false)
        viewModel = nil
    }
}

/// Scene-Delegate fuer die vom Accessory verbundene Beamer-Scene. UIKit
/// instanziiert ihn ueber `UISceneConfiguration.delegateClass`.
@available(iOS 27, *)
final class ExternalDisplaySceneDelegate: UIResponder, UIWindowSceneDelegate {

    var window: UIWindow?
    private var session: ExternalDisplaySession?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard
            let windowScene = scene as? UIWindowScene,
            let displaySession = connectionOptions.sceneAccessoryUserInfo as? ExternalDisplaySession,
            displaySession.isActive,
            let viewModel = displaySession.viewModel
        else { return }

        let newWindow = UIWindow(windowScene: windowScene)
        newWindow.rootViewController = UIHostingController(
            rootView: PresentationMirrorView(viewModel: viewModel)
        )
        // Nicht-interaktive Scene: sichtbar machen, ohne Key-Status zu ziehen.
        newWindow.isHidden = false
        window = newWindow
        self.session = displaySession
        // Erst jetzt sind Freeze und Blackout sinnvoll.
        displaySession.didConnect(window: newWindow)
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        let closedWindow = window
        window?.isHidden = true
        window = nil
        // Setzt im ViewModel auch Freeze und Blackout zurueck (sofern die
        // Sitzung noch laeuft).
        session?.didDisconnect(window: closedWindow)
        session = nil
    }
}

/// Unsichtbarer View-Controller, der den Beamer-Accessory registriert,
/// solange die Praesentation angezeigt wird.
@available(iOS 27, *)
final class ExternalDisplayAccessoryViewController: UIViewController {

    private let controller: ExternalDisplayController

    init(controller: ExternalDisplayController) {
        self.controller = controller
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func loadView() {
        let anchor = UIView()
        anchor.backgroundColor = .clear
        anchor.isUserInteractionEnabled = false
        anchor.accessibilityElementsHidden = true
        view = anchor
    }

    // Registriert erst in `viewDidAppear`: Dann haengt der Controller sicher in
    // der Hierarchie des (per fullScreenCover) praesentierten Hosting-
    // Controllers und die Praesentations-Transition ist abgeschlossen.
    // Abgemeldet wird NICHT in `viewDidDisappear` — das feuert auch, wenn ein
    // Vollbild-Medium (QuickLook, Safari) darueber liegt, und wuerde den
    // Beamer mitten in der Stunde abschalten. Abmelden: `ExternalDisplayController.end()`
    // (onDisappear der PresentationView) bzw. `dismantleUIViewController`.
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        controller.attachAccessoryHost(self)
    }

    /// Meldet den Accessory ab, falls dieser Controller ihn registriert hat.
    func detachFromController() {
        controller.detachAccessoryHost(self)
    }
}

/// SwiftUI-Anker fuer `ExternalDisplayAccessoryViewController`; wird in
/// `PresentationView` als Hintergrund eingehaengt.
@available(iOS 27, *)
struct ExternalDisplayAccessoryView: UIViewControllerRepresentable {

    let controller: ExternalDisplayController

    func makeUIViewController(context: Context) -> ExternalDisplayAccessoryViewController {
        ExternalDisplayAccessoryViewController(controller: controller)
    }

    func updateUIViewController(_ uiViewController: ExternalDisplayAccessoryViewController, context: Context) {}

    static func dismantleUIViewController(
        _ uiViewController: ExternalDisplayAccessoryViewController,
        coordinator: ()
    ) {
        uiViewController.detachFromController()
    }
}
