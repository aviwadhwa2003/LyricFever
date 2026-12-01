//
//  FloatingPanel.swift
//  Lyric Fever
//
//  Created by Avi Wadhwa on 2024-10-29.
//

// Taken from the Cindori blog, updated to fit my needs

import SwiftUI

extension View {
    func floatingPanel<Content: View>(isPresented: Binding<Bool>,
                                      contentRect: CGRect = CGRect(x: 0, y: 0, width: 800, height: 100),
                                      @ViewBuilder content: @escaping () -> Content) -> some View {
        self.modifier(FloatingPanelModifier(isPresented: isPresented, contentRect: contentRect, view: content))
    }
}

struct FloatingPanelModifier<PanelContent: View>: ViewModifier {
    @Binding var isPresented: Bool
    var contentRect: CGRect
    @ViewBuilder let view: () -> PanelContent
    @State var panel: FloatingPanel<PanelContent>?
 
    func body(content: Content) -> some View {
        content
            .onAppear {
                panel = FloatingPanel(view: view, contentRect: contentRect, isPresented: $isPresented)
                if panel?.restorePosition() != true {
                    panel?.center()
                }
                if isPresented {
                    present()
                }
            }.onDisappear {
                panel?.close()
                panel = nil
            }.onChange(of: isPresented) {
                if isPresented {
                    panel?.fadeIn()
                } else {
                    let shouldTrackPointerExit = ViewModel.shared.userDefaultStorage.karaoke
                        && ViewModel.shared.karaokeModeHovering
                    panel?.fadeOut(keepingHoverTracking: shouldTrackPointerExit)
                }
            }
            .onChange(of: ViewModel.shared.userDefaultStorage.karaoke) {
                if !ViewModel.shared.userDefaultStorage.karaoke {
                    ViewModel.shared.karaokeModeHovering = false
                    panel?.fadeOut()
                }
            }
    }
 
    func present() {
        panel?.fadeIn()
    }
}

private struct FloatingPanelKey: EnvironmentKey {
    static let defaultValue: NSPanel? = nil
}
 
extension EnvironmentValues {
    var floatingPanel: NSPanel? {
        get { self[FloatingPanelKey.self] }
        set { self[FloatingPanelKey.self] = newValue }
    }
}

class FloatingPanel<Content: View>: NSPanel {
    private static var savedOriginDefaultsKey: String { "karaokeWindowOrigin" }
    private static var screenNumberKey: NSDeviceDescriptionKey { NSDeviceDescriptionKey("NSScreenNumber") }
    @Binding var isPresented: Bool
    private var isSnappedToCenter: Bool = false
    private let snapThreshold: CGFloat = 25.0
    private var dragStartMouseLocation: NSPoint?
    private var dragStartWindowOrigin: NSPoint?
    private var visibilityTransitionID = 0
    private var hoverExitGlobalMonitor: Any?
    private var hoverExitLocalMonitor: Any?

    init(view: () -> Content,
             contentRect: NSRect,
             backing: NSWindow.BackingStoreType = .buffered,
             defer flag: Bool = false,
             isPresented: Binding<Bool>) {
        self._isPresented = isPresented
     
        super.init(contentRect: contentRect,
                   styleMask: [.nonactivatingPanel, .fullSizeContentView, .closable],
                   backing: .buffered,
                   defer: true)
     
        isFloatingPanel = true
        level = .mainMenu
     
        collectionBehavior.insert(.canJoinAllSpaces)
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = false
        hidesOnDeactivate = false
        backgroundColor = NSColor.clear
        ignoresMouseEvents = false
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
        contentView = NSHostingView(rootView: view()
            .environment(\.floatingPanel, self))
        hasShadow = false
    }
    
    override func resignMain() {
        super.resignMain()
    }
    
    func fadeIn() {
        visibilityTransitionID += 1
        stopHoverExitTracking()
        ignoresMouseEvents = false
        orderFront(nil)
        self.alphaValue = 0.0
        NSAnimationContext.runAnimationGroup { animation in
            animation.duration = 0.15
            self.animator().alphaValue = 1.0
        }
    }
    
    func fadeOut(keepingHoverTracking: Bool = false) {
        visibilityTransitionID += 1
        let transitionID = visibilityTransitionID
        NSAnimationContext.runAnimationGroup { animation in
            animation.duration = 0.1
            animation.completionHandler = { [weak self] in
                guard let self,
                      self.visibilityTransitionID == transitionID,
                      !self.isPresented else { return }

                self.alphaValue = 0
                if keepingHoverTracking,
                   ViewModel.shared.userDefaultStorage.karaoke,
                   ViewModel.shared.karaokeModeHovering {
                    self.ignoresMouseEvents = true
                    self.startHoverExitTracking()
                } else {
                    self.stopHoverExitTracking()
                    self.ignoresMouseEvents = false
                    self.orderOut(nil)
                }
            }
            self.animator().alphaValue = 0.0
        }
    }

    private func startHoverExitTracking() {
        guard hoverExitGlobalMonitor == nil, hoverExitLocalMonitor == nil else { return }
        let eventMask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        hoverExitGlobalMonitor = NSEvent.addGlobalMonitorForEvents(matching: eventMask) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.restoreAfterPointerLeaves()
            }
        }
        hoverExitLocalMonitor = NSEvent.addLocalMonitorForEvents(matching: eventMask) { [weak self] event in
            self?.restoreAfterPointerLeaves()
            return event
        }
        restoreAfterPointerLeaves()
    }

    private func stopHoverExitTracking() {
        if let hoverExitGlobalMonitor {
            NSEvent.removeMonitor(hoverExitGlobalMonitor)
            self.hoverExitGlobalMonitor = nil
        }
        if let hoverExitLocalMonitor {
            NSEvent.removeMonitor(hoverExitLocalMonitor)
            self.hoverExitLocalMonitor = nil
        }
    }

    private func restoreAfterPointerLeaves() {
        guard !frame.contains(NSEvent.mouseLocation) else { return }

        if ViewModel.shared.karaokeModeHovering {
            ViewModel.shared.karaokeModeHovering = false
        }
        stopHoverExitTracking()
        guard !isPresented else { return }

        visibilityTransitionID += 1
        ignoresMouseEvents = false
        orderOut(nil)
    }
    
     
    override func close() {
        savePosition()
        visibilityTransitionID += 1
        let transitionID = visibilityTransitionID
        stopHoverExitTracking()
        NSAnimationContext.runAnimationGroup { animation in
            animation.completionHandler = { [weak self] in
                guard let self, self.visibilityTransitionID == transitionID else { return }
                self.closePanel()
            }
            self.animator().alphaValue = 0.0
        }
    }

    private func closePanel() {
        super.close()
    }
    
    override var canBecomeMain: Bool {
        return true
    }
    override func center() {
        guard let rect = (self.screen ?? NSScreen.main)?.visibleFrame else { return }
        self.setFrameOrigin(NSPoint(
            x: rect.minX + (rect.width - self.frame.width) / 2,
            y: rect.minY + (rect.height - self.frame.height) / 5
        ))
    }

    @discardableResult
    func restorePosition() -> Bool {
        guard let savedValue = UserDefaults.standard.object(forKey: Self.savedOriginDefaultsKey) else {
            return false
        }

        let savedPosition: [String: Any]
        if let dictionary = savedValue as? [String: Any] {
            savedPosition = dictionary
        } else if let savedOrigin = savedValue as? [Double], savedOrigin.count == 2 {
            // Read the original absolute-coordinate format and upgrade it below.
            savedPosition = [
                "originX": savedOrigin[0],
                "originY": savedOrigin[1]
            ]
        } else {
            return false
        }

        guard let originX = savedPosition["originX"] as? Double,
              let originY = savedPosition["originY"] as? Double else {
            return false
        }

        let savedOrigin = NSPoint(x: originX, y: originY)
        let savedFrame = NSRect(origin: savedOrigin, size: frame.size)
        let savedScreenNumber = (savedPosition["screenNumber"] as? NSNumber)?.uint32Value

        guard let screen = savedScreenNumber.flatMap({ number in
            NSScreen.screens.first { Self.screenNumber(for: $0) == number }
        }) ?? Self.screen(for: savedFrame) else {
            return false
        }

        let screenFrame = screen.frame
        let desiredX: CGFloat
        let desiredY: CGFloat
        if savedScreenNumber == Self.screenNumber(for: screen),
           let offsetX = savedPosition["offsetX"] as? Double,
           let offsetY = savedPosition["offsetY"] as? Double {
            // Keep the same point on the same display even if the Dock or menu bar
            // changes the display's visibleFrame between launches.
            desiredX = screenFrame.minX + offsetX
            desiredY = screenFrame.minY + offsetY
        } else {
            desiredX = savedOrigin.x
            desiredY = savedOrigin.y
        }

        let desiredFrame = NSRect(origin: NSPoint(x: desiredX, y: desiredY), size: frame.size)
        let visibleFrame = screen.visibleFrame
        let placementBounds = visibleFrame.contains(desiredFrame) ? screenFrame : visibleFrame
        let maxX = max(placementBounds.minX, placementBounds.maxX - frame.width)
        let maxY = max(placementBounds.minY, placementBounds.maxY - frame.height)
        let x = min(max(desiredX, placementBounds.minX), maxX)
        let y = min(max(desiredY, placementBounds.minY), maxY)
        setFrameOrigin(NSPoint(x: x, y: y))
        savePosition()
        return true
    }

    private func savePosition() {
        guard let screen = Self.screen(for: frame) else { return }

        var savedPosition: [String: Any] = [
            "originX": Double(frame.origin.x),
            "originY": Double(frame.origin.y),
            "offsetX": Double(frame.origin.x - screen.frame.minX),
            "offsetY": Double(frame.origin.y - screen.frame.minY)
        ]
        if let screenNumber = Self.screenNumber(for: screen) {
            savedPosition["screenNumber"] = NSNumber(value: screenNumber)
        }
        UserDefaults.standard.set(savedPosition, forKey: Self.savedOriginDefaultsKey)
    }

    private static func screenNumber(for screen: NSScreen) -> UInt32? {
        (screen.deviceDescription[screenNumberKey] as? NSNumber)?.uint32Value
    }

    private static func screen(for rect: NSRect) -> NSScreen? {
        let candidates = NSScreen.screens.map { screen in
            let screenFrame = screen.frame
            let intersection = screenFrame.intersection(rect)
            let overlapArea = max(0, intersection.width) * max(0, intersection.height)
            let distanceX = max(0, max(screenFrame.minX - rect.maxX, rect.minX - screenFrame.maxX))
            let distanceY = max(0, max(screenFrame.minY - rect.maxY, rect.minY - screenFrame.maxY))
            return (screen, overlapArea, distanceX * distanceX + distanceY * distanceY)
        }

        if let mostOverlapped = candidates.max(by: { $0.1 < $1.1 }), mostOverlapped.1 > 0 {
            return mostOverlapped.0
        }
        return candidates.min(by: { $0.2 < $1.2 })?.0
    }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            dragStartMouseLocation = NSEvent.mouseLocation
            dragStartWindowOrigin = self.frame.origin
            super.sendEvent(event)
        case .leftMouseDragged:
            guard let startMouse = dragStartMouseLocation,
                  let startOrigin = dragStartWindowOrigin else {
                super.sendEvent(event)
                return
            }
            let currentMouse = NSEvent.mouseLocation
            let deltaX = currentMouse.x - startMouse.x
            let deltaY = currentMouse.y - startMouse.y
            var newOrigin = NSPoint(x: startOrigin.x + deltaX, y: startOrigin.y + deltaY)

            if let screenFrame = (self.screen ?? NSScreen.main)?.frame {
                let windowCenterX = newOrigin.x + self.frame.width / 2
                let distanceFromCenter = abs(windowCenterX - screenFrame.midX)
                if distanceFromCenter <= snapThreshold {
                    let snappedOriginX = screenFrame.minX + (screenFrame.width - self.frame.width) / 2
                    if !isSnappedToCenter {
                        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                        isSnappedToCenter = true
                    }
                    newOrigin.x = snappedOriginX
                } else {
                    isSnappedToCenter = false
                }
            }

            self.setFrameOrigin(newOrigin)
            savePosition()
            // Don't call super — AppKit would otherwise also try to move the window
        case .leftMouseUp:
            dragStartMouseLocation = nil
            dragStartWindowOrigin = nil
            isSnappedToCenter = false
            savePosition()
            super.sendEvent(event)
        default:
            super.sendEvent(event)
        }
    }
}
