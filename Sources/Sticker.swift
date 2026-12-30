import AppKit

extension NSScreen {
    static var currentFrame: CGRect {
        (screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? main ?? screens.first)?.visibleFrame
            ?? CGRect(x: 0,y: 0,width: 1280,height: 800)
    }
    static func bestFrame(for rect: CGRect) -> CGRect {
        Placement.closest(rect,in: screens.map(\.visibleFrame))
    }
}

final class Sticker: NSPanel {
    weak var owner: PhotoApp?
    var pin: Pin
    private var base: CGImage
    private(set) var player: GIFPlayer?
    private let canvas = StickerView(frame:.zero)
    var busy = false { didSet { canvas.progress(busy) } }
    var locked: Bool { owner?.lockRequested == true && !editing }
    var editing: Bool { owner?.isEditing(pin.id) == true }
    static let desktopLevel = NSWindow.Level(rawValue:Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    init(_ pin: Pin, image: CGImage, owner: PhotoApp) {
        self.owner = owner
        self.pin = pin
        self.base = image
        super.init(contentRect: pin.rect, styleMask:[.borderless,.nonactivatingPanel], backing:.buffered, defer:false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isFloatingPanel = false
        isMovable = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces,.stationary,.ignoresCycle,.fullScreenNone]
        contentView = canvas
        player = GIFPlayer(url:owner.shelf.gifURL(pin.id)) { [weak self] frame in
            self?.canvas.picture = frame
            self?.canvas.needsDisplay = true
        }
        refresh()
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    var floatsAboveApps: Bool { pin.alwaysOnTop == true }
    var menuThumbnail: NSImage {
        let size = NSSize(width:32 * min(1,aspect),height:32 * min(1,1/aspect))
        return NSImage(cgImage:base,size:size)
    }
    func applyMode(show: Bool) {
        player?.setPlaying(show && pin.paused != true)
        if floatsAboveApps { level = .floating }
        else { level = editing ? .normal : Self.desktopLevel }
        // 잠가도 우클릭 메뉴로 잠금을 풀 수 있어야 한다.
        ignoresMouseEvents = false
        canvas.needsDisplay = true
        if !show { orderOut(nil) }
        else if editing || floatsAboveApps { orderFrontRegardless() }
        else { orderFront(nil) }
    }
    func fitScreen() {
        setFrame(Placement.fit(frame,in:NSScreen.bestFrame(for:frame)),display:true)
    }
    var aspect: CGFloat { CGFloat(base.width)/CGFloat(base.height) }
    func resize(_ length: CGFloat, origin: CGRect? = nil) {
        let original = origin ?? frame
        let result = Placement.resized(original,aspect:aspect,length:length,
                                       in:NSScreen.bestFrame(for:original),topLeft:origin != nil)
        setFrame(result,display:true)
    }
    func refresh() {
        canvas.picture = pin.outline ? Pixels.bordered(base) : base
        canvas.needsDisplay = true
        invalidateShadow()
    }
    func replace(_ image: CGImage, cutout: Bool) {
        base = image
        pin.cutout = cutout
        resize(max(frame.width,frame.height))
        refresh()
        owner?.save()
    }
    func record() -> Pin {
        pin.rect = frame
        return pin
    }
    func menuForPhoto() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, _ action: Selector, _ symbol: String, checked: Bool = false, enabled: Bool = true) {
            let item = menu.addItem(withTitle:title, action:action, keyEquivalent:"")
            item.target = self
            item.image = NSImage(systemSymbolName:symbol,accessibilityDescription:nil)
            item.state = checked ? .on : .off
            item.isEnabled = enabled
        }
        add("맨 앞으로 가져오기",#selector(toFront),"arrow.up.to.line",checked:floatsAboveApps)
        add("맨 뒤로 보내기 (바탕화면)",#selector(toBack),"arrow.down.to.line")
        if !editing { add("이 사진 배치 편집",#selector(editPhoto),"arrow.up.left.and.arrow.down.right") }
        menu.addItem(.separator())
        if player != nil {
            let paused = pin.paused == true
            add(paused ? "GIF 재생" : "GIF 일시 정지",#selector(togglePlayback),paused ? "play.fill" : "pause.fill")
        } else {
            add(pin.cutout ? "배경 복원" : "배경 제거",#selector(toggleCut),"person.crop.square",enabled: !busy)
            add("흰색 테두리",#selector(outline),"square.dashed",checked:pin.outline,enabled: !busy)
        }
        if !pin.cutout { add("모서리 둥글게",#selector(roundCorners),"rectangle.roundedtop",checked:pin.rounded) }
        menu.addItem(.separator())
        add("크게",#selector(bigger),"plus.magnifyingglass")
        add("작게",#selector(smaller),"minus.magnifyingglass")
        if owner?.items.contains(where:{ $0 !== self && $0.floatsAboveApps == floatsAboveApps }) == true {
            add("사진 중 맨 앞으로",#selector(frontOfGroup),"square.2.layers.3d.top.filled")
        }
        menu.addItem(.separator())
        add("바탕화면에서 떼기",#selector(takeOff),"trash",enabled: !busy)
        menu.addItem(.separator())
        owner?.appendControls(to:menu,onPhoto:true)
        return menu
    }
    @objc private func togglePlayback() {
        pin.paused = pin.paused != true
        player?.setPlaying(isVisible && pin.paused != true)
        owner?.save()
    }
    @objc private func toggleCut() { owner?.toggleCut(self) }
    @objc private func outline() { pin.outline.toggle(); refresh(); owner?.save() }
    @objc private func roundCorners() { pin.rounded.toggle(); canvas.needsDisplay = true; invalidateShadow(); owner?.save() }
    @objc private func bigger() { resize(max(frame.width,frame.height)*1.2); owner?.save() }
    @objc private func smaller() { resize(max(frame.width,frame.height)/1.2); owner?.save() }
    @objc private func editPhoto() { owner?.beginEditing(only:[pin.id]) }
    @objc func toFront() { owner?.move(self,to:.aboveApps) }
    @objc private func toBack() { owner?.move(self,to:.desktop) }
    @objc private func frontOfGroup() { owner?.move(self,to:.frontOfGroup) }
    @objc private func takeOff() { owner?.remove(self) }
}

private final class StickerView: NSView {
    private var sticker: Sticker? { window as? Sticker }
    var picture: CGImage?
    private let spinner = NSProgressIndicator()
    private var start: (point: CGPoint, frame: CGRect, resizing: Bool)?
    private var handle: CGRect { CGRect(x: bounds.maxX-30,y:0,width:30,height:30) }
    private var handlesVisible: Bool { sticker?.editing == true && sticker?.locked == false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        guard let sticker, let picture, let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(dirtyRect)
        let round = sticker.pin.rounded && !sticker.pin.cutout
        let r = round ? min(22,min(bounds.width,bounds.height)*0.094) : 0
        ctx.saveGState()
        NSBezierPath(roundedRect:bounds, xRadius:r, yRadius:r).addClip()
        ctx.interpolationQuality = .high
        ctx.draw(picture, in:bounds)
        ctx.restoreGState()
        if handlesVisible {
            let tint = NSColor(srgbRed:0.16,green:0.4,blue:0.94,alpha:1)
            let grip = NSBezierPath(ovalIn:handle.insetBy(dx:5,dy:5))
            tint.setFill(); grip.fill()
            NSColor.white.setStroke(); grip.lineWidth = 2; grip.stroke()
            let icon = NSBezierPath()
            icon.lineWidth = 1.6; icon.lineCapStyle = .round; icon.lineJoinStyle = .round
            let x = handle.midX, y = handle.midY
            icon.move(to: CGPoint(x:x-4,y:y+4)); icon.line(to:CGPoint(x:x+4,y:y-4))
            icon.move(to: CGPoint(x:x-4,y:y)); icon.line(to:CGPoint(x:x-4,y:y+4)); icon.line(to:CGPoint(x:x,y:y+4))
            icon.move(to: CGPoint(x:x+4,y:y)); icon.line(to:CGPoint(x:x+4,y:y-4)); icon.line(to:CGPoint(x:x,y:y-4))
            icon.stroke()
        }
    }
    func progress(_ active: Bool) {
        if active {
            spinner.style = .spinning
            spinner.controlSize = .regular
            spinner.frame = CGRect(x:bounds.midX-12,y:bounds.midY-12,width:24,height:24)
            spinner.autoresizingMask = [.minXMargin,.maxXMargin,.minYMargin,.maxYMargin]
            addSubview(spinner)
            spinner.startAnimation(nil)
        } else {
            spinner.stopAnimation(nil)
            spinner.removeFromSuperview()
        }
    }
    override func menu(for event: NSEvent) -> NSMenu? { sticker?.menuForPhoto() }
    override func mouseDown(with event: NSEvent) {
        guard let sticker else { return }
        if event.modifierFlags.contains(.control) {
            NSMenu.popUpContextMenu(sticker.menuForPhoto(), with:event, for:self)
            return
        }
        guard !sticker.locked else { return }
        let grip = handlesVisible && handle.contains(convert(event.locationInWindow,from:nil))
        start = (NSEvent.mouseLocation, sticker.frame, grip)
    }
    override func mouseDragged(with event: NSEvent) {
        guard let start, let sticker, !sticker.locked else { return }
        let point = NSEvent.mouseLocation
        let dx = point.x-start.point.x, dy = point.y-start.point.y
        if start.resizing {
            let w = start.frame.width, h = start.frame.height
            let factor = 1+(dx*w-dy*h)/(w*w+h*h)
            sticker.resize(max(w,h)*factor,origin:start.frame)
        } else {
            sticker.setFrameOrigin(CGPoint(x:start.frame.minX+dx,y:start.frame.minY+dy))
        }
    }
    override func mouseUp(with event: NSEvent) {
        guard start != nil, let sticker else { return }
        start = nil
        sticker.fitScreen()
        sticker.owner?.save()
    }
    override func magnify(with event: NSEvent) {
        guard let sticker, !sticker.locked else { return }
        sticker.resize(max(sticker.frame.width,sticker.frame.height)*(1+event.magnification))
        if event.phase == .ended || event.phase == .cancelled { sticker.owner?.save() }
    }
}
