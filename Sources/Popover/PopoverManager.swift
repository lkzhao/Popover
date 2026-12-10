import UIKit
import BaseToolbox
import KeyboardManager

public struct PopoverData {
    public let view: PopoverView
    public let backgroundView: UIView?
    public let gesture: PopoverDismissGesture?
    public var config: PopoverConfig
}

public class PopoverManager: NSObject {
    public static let shared = PopoverManager()

    public private(set) var popovers: [PopoverData] = []
    public var currentPopover: PopoverView? {
        popovers.last?.view
    }
    public var currentPopoverConfig: PopoverConfig? {
        get {
            popovers.last?.config
        }
        set {
            if let newValue = newValue, !popovers.isEmpty {
                popovers[popovers.count - 1].config = newValue
            }
        }
    }
    public var currentBackgroundOverlay: UIView? {
        popovers.last?.backgroundView
    }

    override init() {
        super.init()
        KeyboardManager.shared.addHeightObserver(self)
    }

    public func show(
        popover: UIView,
        at: UIView,
        space: CGFloat = 10,
        showOnTop: Bool? = nil,
        showBackgroundOverlay: Bool = true,
        showTriangle: Bool = true,
        container: UIView? = nil
    ) {
        guard let container = container ?? at.window else { return }
        let maxSize = container.bounds.size.inset(by: UIEdgeInsets(top: 5, left: 5, bottom: 5, right: 5))
        let size = popover.sizeThatFits(maxSize)
        let shouldShowOnTop = container.convert(.zero, from: at).y > container.safeAreaInsets.top + 5 + size.height + space
        let showOnTop = showOnTop ?? shouldShowOnTop
        let position = CGPoint(x: at.bounds.midX, y: showOnTop ? -space : at.bounds.maxY + space)
        show(
            popover: popover,
            container: container,
            position: container.convert(position, from: at),
            showOnTop: showOnTop,
            showBackgroundOverlay: showBackgroundOverlay,
            showTriangle: showTriangle)
    }

    public func show(
        popover: UIView,
        duration: TimeInterval = .infinity,
        identifier: String? = nil,
        insets: UIEdgeInsets = .zero,
        backgroundColor: UIColor = PopoverConfig.defaultBackgroundColor,
        cornerRadius: CGFloat = PopoverConfig.defaultCornerRadius,
        container: UIView = PopoverConfig.defaultContainer!,
        position: CGPoint = PopoverConfig.defaultContainer!.bounds.center,
        showOnTop: Bool = true,
        showBackgroundOverlay: Bool = true,
        dismissByBackgroundTap: Bool = true,
        alignLeft: Bool = false,
        showTriangle: Bool = true
    ) {
        var config = PopoverConfig(container: container)
        config.duration = duration
        config.identifier = identifier
        config.insets = insets
        config.backgroundColor = backgroundColor
        config.cornerRadius = cornerRadius
        config.container = container
        config.showBackgroundOverlay = showBackgroundOverlay
        config.dismissByBackgroundTap = dismissByBackgroundTap
        config.showTriangle = showTriangle
        config.positioning.verticalAlignment = showOnTop ? .before : .after
        config.positioning.horizontalAlignment = alignLeft ? .start : .center
        config.sourceRect = CGRect(center: position, size: .zero)
        show(popover: popover, config: config)
    }

    @objc func didTouch(gr: PopoverDismissGesture) {
        if let lastPopover = popovers.last, lastPopover.gesture == gr {
            for popoverData in popovers.reversed() {
                if popoverData.view.point(inside: gr.location(in: popoverData.view), with: nil) {
                    break
                }
                if !popoverData.config.dismissByBackgroundTap || !(popoverData.config.onBackgroundTap?(gr) ?? true) {
                    break
                }
                let id = popoverData.view.identifier
                delay {
                    PopoverManager.shared.hide(id: id)
                }
                if popoverData.config.shouldBlockBackgroundTapGesture {
                    break
                }
            }
        }
    }

    public func show(popover: UIView, config: PopoverConfig) {
        if popovers.contains(where: { $0.view.identifier == config.identifier }) {
            // skip if identifier matches
            return
        }

        let container = config.container

        if config.dismissPreviousPopover {
            dismissAll()
        }

        let popoverWrapper = PopoverView(identifier: config.identifier ?? UUID().uuidString)
        popoverWrapper.contentWrapperView.cornerRadius = config.cornerRadius
        popoverWrapper.insets = config.insets
        popoverWrapper.contentView = popover
        popoverWrapper.zPosition = 10
        popoverWrapper.contentWrapperView.backgroundColor = config.backgroundColor
        popoverWrapper.contentWrapperView.clipsToBounds = config.clipsToBounds
        popoverWrapper.triangle.fillColor = config.triangleColor ?? config.backgroundColor
        popoverWrapper.shadowRadius = config.shadowRadius
        popoverWrapper.shadowOpacity = config.shadowOpacity
        popoverWrapper.shadowColor = config.shadowColor
        popoverWrapper.shadowOffset = config.shadowOffset
        popoverWrapper.entryTransform = self.layout(popover: popoverWrapper, config: config)
        popoverWrapper.transform = popoverWrapper.entryTransform

        var backgroundOverlay: UIView? = nil
        if config.showBackgroundOverlay {
            backgroundOverlay = UIView().then {
                $0.backgroundColor = config.backgroundOverlayColor
            }
        }

        let gesture = PopoverDismissGesture(target: self, action: #selector(didTouch(gr:)))
        gesture.blockTap = config.shouldBlockBackgroundTapGesture
        if config.dismissByBackgroundTap {
            container.addGestureRecognizer(gesture)
        }

        if !config.showTriangle {
            popoverWrapper.triangle.isHidden = true
        }
        if let backgroundOverlay = backgroundOverlay {
            backgroundOverlay.zPosition = 10
            backgroundOverlay.frame = container.bounds
            backgroundOverlay.alpha = 0
            container.addSubview(backgroundOverlay)
        }
        container.addSubview(popoverWrapper)
        popovers.append(PopoverData(view: popoverWrapper, backgroundView: backgroundOverlay, gesture: gesture, config: config))
        popoverWrapper.alpha = 0
        UIView.animate(
            withDuration: config.appearingAnimationDuration,
            delay: config.delay,
            usingSpringWithDamping: config.appearingAnimationSpringDamping,
            initialSpringVelocity: config.appearingAnimationInitialSpringVelocity,
            options: [.beginFromCurrentState, .allowUserInteraction],
            animations: {
                backgroundOverlay?.alpha = 1
                popoverWrapper.transform = .identity
                popoverWrapper.alpha = 1
            })

        if config.duration != .infinity {
            let id = popoverWrapper.identifier
            popoverWrapper.hideTimer = Timer.scheduledTimer(withTimeInterval: config.duration, repeats: false, block: { [weak self] _ in
                self?.hide(id: id)
            })
        }
    }

    func origin(positioning: PopoverConfig.PopoverPositioning, sourceRect: CGRect, size: CGSize, containerRect: CGRect)
    -> CGPoint
    {
        let spacing = positioning.spacing
        var popoverOrigin = CGPoint.zero
        switch positioning.horizontalAlignment {
        case .before:
            popoverOrigin.x = sourceRect.minX - size.width - spacing.width
        case .start:
            popoverOrigin.x = sourceRect.minX + spacing.width
        case .center:
            popoverOrigin.x = sourceRect.midX - size.width / 2
        case .end:
            popoverOrigin.x = sourceRect.maxX - size.width - spacing.width
        case .after:
            popoverOrigin.x = sourceRect.maxX + spacing.width
        }
        switch positioning.verticalAlignment {
        case .before:
            popoverOrigin.y = sourceRect.minY - size.height - spacing.height
        case .start:
            popoverOrigin.y = sourceRect.minY + spacing.height
        case .center:
            popoverOrigin.y = sourceRect.midY - size.height / 2
        case .end:
            popoverOrigin.y = sourceRect.maxY - size.height - spacing.height
        case .after:
            popoverOrigin.y = sourceRect.maxY + spacing.height
        }
        popoverOrigin.x = popoverOrigin.x.clamp(containerRect.minX, containerRect.maxX - size.width)
        popoverOrigin.y = popoverOrigin.y.clamp(containerRect.minY, containerRect.maxY - size.height)
        return popoverOrigin
    }

    /// `point`, in `container`, moved to the nearest pixel of the screen it's on.
    func pixelAligned(_ point: CGPoint, in container: UIView) -> CGPoint {
        let traitScale = container.traitCollection.displayScale
        let scale = container.window?.screen.scale ?? (traitScale > 0 ? traitScale : UIScreen.main.scale)
        guard scale > 0 else { return point }
        // Pixels are counted from the window, as the container itself may sit between them.
        let space: UIView = container.window ?? container
        let pointInSpace = space.convert(point, from: container)
        let aligned = CGPoint(x: (pointInSpace.x * scale).rounded() / scale, y: (pointInSpace.y * scale).rounded() / scale)
        return container.convert(aligned, from: space)
    }

    // return: Entry Transform
    func layout(popover: PopoverView, config: PopoverConfig) -> CGAffineTransform {
        let container = config.container
        let sourceRect = config.sourceRect
        let safeAreaInsets = config.ignoreSafeAreaInsets ? .zero : container.safeAreaInsets
        let keyboardHeight: CGFloat = config.ignoreKeyboard ? 0 : KeyboardManager.shared.keyboardHeight
        let containerRect = container.bounds.inset(by: config.containerInsets).inset(
            by: UIEdgeInsets(
                top: safeAreaInsets.top, left: safeAreaInsets.left,
                bottom: max(safeAreaInsets.bottom, keyboardHeight), right: safeAreaInsets.right))
        var size = popover.sizeThatFits(containerRect.size.inset(by: config.insets)).inset(by: -config.insets)
        size.height = min(containerRect.height, size.height)
        size.width = min(containerRect.width, size.width)

        popover.bounds = CGRect(x: 0, y: 0, width: size.width, height: size.height)
        popover.layoutSubviews()
        
        var popoverOrigin = origin(
            positioning: config.positioning, sourceRect: sourceRect, size: size, containerRect: containerRect)
        if config.snapsToPixels {
            popoverOrigin = pixelAligned(popoverOrigin, in: container)
        }
        let transformOrigin = origin(
            positioning: config.transformPositioning ?? config.positioning, sourceRect: config.sourceRect, size: .zero,
            containerRect: containerRect)
        let localTransformOrigin = transformOrigin - popoverOrigin
        popover.layer.anchorPoint = .zero
        popover.layer.position = popoverOrigin
        if config.positioning.verticalAlignment == .start || config.positioning.verticalAlignment == .after {
            popover.triangle.center = localTransformOrigin + CGPoint(x: 0, y: 8)
            popover.triangle.transform = CGAffineTransform.identity.scaledBy(x: 1, y: -1).rotated(by: CGFloat.pi / 4)
        } else {
            popover.triangle.center = localTransformOrigin + CGPoint(x: 0, y: -8)
        }

        switch config.transitionType {
        case .tooltip:
            return CGAffineTransform.identity.translatedBy(x: localTransformOrigin.x, y: localTransformOrigin.y)
                .scaledBy(x: 0.1, y: 0.1).translatedBy(x: -localTransformOrigin.x, y: -localTransformOrigin.y)
        case .notification:
            return CGAffineTransform.identity.translatedBy(x: 0, y: localTransformOrigin.y - popover.bounds.midY)
        }
    }

    public func relayout() {
        for popoverData in popovers {
            _ = layout(popover: popoverData.view, config: popoverData.config)
        }
    }

    @objc public func dismiss() {
        hide()
    }

    @objc public func dismissAll() {
        hideAll()
    }

    public func hide(completion: (() -> Void)? = nil) {
        guard let id = popovers.last?.view.identifier else { return }
        hide(id: id, completion: completion)
    }

    public func hide(id: String, completion: (() -> Void)? = nil) {
        if let popoverIndex = popovers.lastIndex(where: { $0.view.identifier == id }) {
            let popoverData = popovers.remove(at: popoverIndex)
            let entryTransform = popoverData.config.isSourceRectValid ? self.layout(popover: popoverData.view, config: popoverData.config) : popoverData.view.entryTransform
            if let gesture = popoverData.gesture {
                gesture.view?.removeGestureRecognizer(gesture)
            }
            UIView.animate(
                withDuration: popoverData.config.disappearingAnimationDuration, delay: 0, options: [.beginFromCurrentState],
                animations: {
                    popoverData.view.transform = entryTransform
                    popoverData.view.alpha = 0
                    popoverData.backgroundView?.alpha = 0
                }
            ) { _ in
                completion?()
                popoverData.backgroundView?.removeFromSuperview()
                popoverData.view.removeFromSuperview()
            }
            popoverData.config.onDismiss?()
        } else {
            completion?()
        }
    }

    public func hideAll() {
        while !popovers.isEmpty {
            hide()
        }
    }
}

extension PopoverManager: KeyboardHeightObserver {
    public func keyboardHeightUpdated(_ keyboardHeight: CGFloat) {
        relayout()
    }
}
