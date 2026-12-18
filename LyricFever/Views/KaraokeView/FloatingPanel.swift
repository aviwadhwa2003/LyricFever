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
                panel?.center()
                if isPresented {
                    present()
                }
            }.onDisappear {
                panel?.close()
                panel = nil
            }.onChange(of: isPresented) {
                if isPresented {
                    panel?.orderFront(nil)
                    panel?.fadeIn()
                } else {
                    panel?.fadeOut()
                }
            }
            .onChange(of: ViewModel.shared.userDefaultStorage.karaoke) {
                if !ViewModel.shared.userDefaultStorage.karaoke {
                    panel?.close()
                }
            }
    }
 
    func present() {
        panel?.orderFront(nil)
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
    @Binding var isPresented: Bool
    private var isSnappedToCenter: Bool = false
    private let snapThreshold: CGFloat = 25.0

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
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
//        let glassview = NSGlassEffectView()
//        appearance = NSAppearance(named: .darkAqua)
        let hostingview = NSHostingView(rootView: view()
            .preferredColorScheme(.dark)
            .environment(\.floatingPanel, self))
//        glassview.translatesAutoresizingMaskIntoConstraints = false
//        hostingview.translatesAutoresizingMaskIntoConstraints = false
//        glassview.contentView = hostingview
//        contentView = glassview
        contentView = hostingview
        hasShadow = false

        NotificationCenter.default.addObserver(self, selector: #selector(syncScreenToViewModel), name: NSWindow.didChangeScreenNotification, object: self)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func syncScreenToViewModel() {
        ViewModel.shared.karaokeScreen = self.screen
    }

    override func resignMain() {
        super.resignMain()
    }
    
    func fadeIn() {
        self.alphaValue = 0.0
        self.animator().alphaValue = 1.0
    }
    
    func fadeOut() {
        NSAnimationContext.runAnimationGroup { animation in
            animation.duration = 0.1
            self.animator().alphaValue = 0.0
        }
    }
    
     
    override func close() {
        NSAnimationContext.runAnimationGroup { animation in
            animation.completionHandler = {
                super.close()
            }
            self.animator().alphaValue = 0.0
        }
    }
    
    override var canBecomeMain: Bool {
        return true
    }
    override func center() {
        let rect = self.screen?.frame
        self.setFrameOrigin(NSPoint(x: (rect!.width - self.frame.width)/2, y: (rect!.height - self.frame.height)/5))
    }

    override func sendEvent(_ event: NSEvent) {
        // Own the whole drag instead of hoping every .leftMouseDragged reaches
        // sendEvent. On recent macOS the SwiftUI hosting view can consume the
        // mouse-down/drag sequence itself, so the old per-event approach (and
        // isMovableByWindowBackground before it) never saw the drag.
        guard event.type == .leftMouseDown, event.clickCount == 1 else {
            super.sendEvent(event)
            return
        }
        let startMouse = NSEvent.mouseLocation
        let startOrigin = frame.origin
        isSnappedToCenter = false

        trackEvents(matching: [.leftMouseDragged, .leftMouseUp],
                    timeout: NSEvent.foreverDuration,
                    mode: .eventTracking) { [weak self] trackedEvent, stop in
            guard let self, let trackedEvent, trackedEvent.type == .leftMouseDragged else {
                stop.pointee = true
                return
            }
            let currentMouse = NSEvent.mouseLocation
            var newOrigin = NSPoint(x: startOrigin.x + (currentMouse.x - startMouse.x),
                                    y: startOrigin.y + (currentMouse.y - startMouse.y))
            newOrigin.x = self.snappedOriginX(for: newOrigin.x)
            self.setFrameOrigin(newOrigin)
        }
        isSnappedToCenter = false
        // The mouse-down is intentionally not forwarded: the karaoke view has no
        // click targets, and forwarding it after the loop ate the mouse-up would
        // leave SwiftUI thinking the button is still held.
    }

    private func snappedOriginX(for proposedX: CGFloat) -> CGFloat {
        guard let screenFrame = (screen ?? NSScreen.main)?.frame else { return proposedX }
        let windowCenterX = proposedX + frame.width / 2
        guard abs(windowCenterX - screenFrame.midX) <= snapThreshold else {
            isSnappedToCenter = false
            return proposedX
        }
        if !isSnappedToCenter {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            isSnappedToCenter = true
        }
        return screenFrame.minX + (screenFrame.width - frame.width) / 2
    }
}
