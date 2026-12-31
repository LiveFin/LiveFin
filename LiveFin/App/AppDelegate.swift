//
//  AppDelegate.swift
//  LiveFin
//
//  Created by KPGamingz on 4/12/25.
//

import CarPlay
import UIKit

@objc(AppDelegate)
class AppDelegate: UIResponder, UIApplicationDelegate {
    
    // Default to portrait for the rest of the app
    static var orientationLock = UIInterfaceOrientationMask.portrait {
        didSet {
            // Push to main thread to ensure UI layout cycle catches the update
            DispatchQueue.main.async {
                guard let windowScene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
                
                // Ensure primary window background is black so foldable seams and margins never show white lines,
                // but never touch system overlay windows (such as UITextEffectsWindow).
                if let keyWindow = windowScene.windows.first(where: { $0.isKeyWindow && type(of: $0) == UIWindow.self }) ?? windowScene.windows.first(where: { type(of: $0) == UIWindow.self }) {
                    keyWindow.backgroundColor = .black
                }
                
                // 1. Force the root view controller to re-evaluate supported orientations.
                // This makes iOS immediately call `supportedInterfaceOrientationsFor` below.
                windowScene.windows.first?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
                
                // 2. Request the physical layout to snap to the new lock
                let preferences = UIWindowScene.GeometryPreferences.iOS(interfaceOrientations: orientationLock)
                windowScene.requestGeometryUpdate(preferences) { error in
                    print("[Orientation] Geometry update error: \(error.localizedDescription)")
                }
            }
        }
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        if connectingSceneSession.role == .carTemplateApplication {
            let sceneConfig = UISceneConfiguration(
                name: "CarPlay Configuration",
                sessionRole: connectingSceneSession.role
            )
            sceneConfig.sceneClass = CPTemplateApplicationScene.self
            sceneConfig.delegateClass = LiveFinCarPlaySceneDelegate.self
            return sceneConfig
        }
        return UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
    }

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        // This is the source of truth the OS checks
        return AppDelegate.orientationLock
    }
}
