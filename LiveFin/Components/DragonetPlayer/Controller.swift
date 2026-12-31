//
//  Controller.swift
//  LiveFin
//
//  Created by KPGamingz on 2/21/26.
//

import UIKit
import AVKit

// MARK: - DragonetPlayerController

/// Subclass of AVPlayerViewController that owns:
///   - Tap-to-toggle gesture for the controls overlay
///   - 3-second auto-hide timer
///   - Landscape-only orientation lock when fullscreen
final class DragonetPlayerController: AVPlayerViewController, UIGestureRecognizerDelegate {

    // MARK: Wired by Coordinator

    weak var coordinator: DragonetPlayer.Coordinator?

    // MARK: Callbacks → SwiftUI

    /// Called on every tap inside the video area.
    var onTap: (() -> Void)?

    /// Called on an upward swipe inside the video area.
    var onSwipeUp: (() -> Void)?

    /// Called on a downward swipe inside the video area.
    var onSwipeDown: (() -> Void)?

    /// Fires when the auto-hide timer expires and controls should disappear.
    var onAutoHide: (() -> Void)?

    // MARK: State

    /// Set by DragonetPlayerView when the layout switches to fullscreen;
    /// triggers an orientation update.
    var isFullscreen: Bool = false {
        didSet {
            guard oldValue != isFullscreen else { return }
            setNeedsUpdateOfSupportedInterfaceOrientations()
        }
    }

    // MARK: Private

    private static let autoHideDelay: TimeInterval = 3.5
    private var hideTimer: Timer?
    private var swipeUpGesture: UISwipeGestureRecognizer?
    private var swipeDownGesture: UISwipeGestureRecognizer?

    // MARK: Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        tap.numberOfTapsRequired = 1
        
        tap.cancelsTouchesInView = false
        
        view.addGestureRecognizer(tap)

        let swipeUp = UISwipeGestureRecognizer(target: self, action: #selector(handleSwipeUp))
        swipeUp.direction = .up
        swipeUp.cancelsTouchesInView = false
        swipeUp.delegate = self
        view.addGestureRecognizer(swipeUp)
        swipeUpGesture = swipeUp

        let swipeDown = UISwipeGestureRecognizer(target: self, action: #selector(handleSwipeDown))
        swipeDown.direction = .down
        swipeDown.cancelsTouchesInView = false
        swipeDown.delegate = self
        view.addGestureRecognizer(swipeDown)
        swipeDownGesture = swipeDown
    }
    
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        player?.play()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        cancelTimer()
    }

    // MARK: Orientation & Layout Fixes

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        isFullscreen ? .landscape : .all
    }
    override var shouldAutorotate: Bool { true }
    
    override var prefersStatusBarHidden: Bool { return true }
    override var prefersHomeIndicatorAutoHidden: Bool { return true }

    // MARK: Gestures

    @objc private func handleTap() {
        onTap?()
    }

    @objc private func handleSwipeUp() {
        onSwipeUp?()
    }

    @objc private func handleSwipeDown() {
        onSwipeDown?()
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        if gestureRecognizer === swipeUpGesture || gestureRecognizer === swipeDownGesture {
            return !(otherGestureRecognizer is UITapGestureRecognizer)
        }
        return false
    }

    // MARK: Auto-hide timer

    func resetAutoHideTimer() {
        cancelTimer()
        hideTimer = Timer.scheduledTimer(
            withTimeInterval: Self.autoHideDelay,
            repeats: false
        ) { [weak self] _ in
            DispatchQueue.main.async { self?.onAutoHide?() }
        }
    }

    func cancelTimer() {
        hideTimer?.invalidate()
        hideTimer = nil
    }
}
