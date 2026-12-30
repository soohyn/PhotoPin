import AppKit
import ServiceManagement

final class PhotoApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let shelf: Shelf
    let state = ImportState()
    private(set) var statusPin: NSStatusItem?
    private var showsPin = true
    private var addPanel: AddWindow?
    private var bar: NSPanel?
    private(set) var items = [Sticker]()
    private var editingIDs = Set<UUID>()
    var editing: Bool { !editingIDs.isEmpty }
    func isEditing(_ id: UUID) -> Bool { editingIDs.contains(id) }
    private(set) var lockRequested = false
    private var hidden = false
    private var writable = true
    private var saveErrorShown = false
    private var openedFiles = false
    private let worker = DispatchQueue(label:"PhotoPin.images",qos:.userInitiated)
    init(shelf: Shelf = .standard) { self.shelf = shelf }

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            try restore()
        } catch {
            writable = false
            alert("배치 정보를 열지 못했어요",details:error.localizedDescription)
            NSApp.terminate(nil)
            return
        }
        NotificationCenter.default.addObserver(self,selector:#selector(screensChanged),
                                               name:NSApplication.didChangeScreenParametersNotification,object:nil)
        if (items.isEmpty || hidden) && !openedFiles { welcome() }
    }
    func restore() throws {
        let layout = try shelf.read()
        let restored = try layout.pins.map { pin -> Sticker in
            let image = try InputImage.file(shelf.url(pin.id,cutout:pin.cutout)).decoded()
            let item = Sticker(pin,image:image,owner:self)
            item.fitScreen()
            return item
        }
        showsPin = layout.statusPinHidden != true
        lockRequested = layout.locked
        hidden = layout.hidden
        items = restored
        updateStatusPin()
        refresh()
    }
    func applicationShouldHandleReopen(_ sender: NSApplication,hasVisibleWindows flag: Bool) -> Bool {
        welcome()
        return true
    }
    func application(_ sender: NSApplication,open urls: [URL]) {
        openedFiles = true
        DispatchQueue.main.async { [weak self] in self?.add(urls.filter(\.isFileURL).map(InputImage.file)) }
    }
    func applicationWillTerminate(_ notification: Notification) {
        if writable && (!items.isEmpty || FileManager.default.fileExists(atPath:shelf.manifest.path)) { save() }
    }
    @objc private func screensChanged() {
        items.forEach { $0.fitScreen() }
        if editing { showBar() }
        if !items.isEmpty { save() }
    }
    func save() {
        guard writable else { return }
        do {
            try persist()
            saveErrorShown = false
        } catch {
            if !saveErrorShown {
                saveErrorShown = true
                alert("배치를 저장하지 못했어요",details:error.localizedDescription)
            }
        }
    }
    private func persist() throws {
        try shelf.save(Layout(pins:items.map { $0.record() },locked:lockRequested,hidden:hidden,statusPinHidden:showsPin ? nil : true))
    }
    // 앞으로 꺼낸 사진이 PhotoPin 자체의 편집 도구나 파일 선택 창을 가리지 않게 한다.
    private var controlLevel: NSWindow.Level {
        if !hidden && items.contains(where: { $0.floatsAboveApps }) {
            return NSWindow.Level(rawValue:NSWindow.Level.floating.rawValue + 1)
        }
        return .normal
    }
    private func refresh() {
        for item in items { item.applyMode(show: !hidden) }
        addPanel?.level = controlLevel
        bar?.level = controlLevel
    }
    func updateStatusPin() {
        if !showsPin {
            if let item = statusPin { NSStatusBar.system.removeStatusItem(item) }
            statusPin = nil
            return
        }
        guard statusPin == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        let symbol = NSImage(systemSymbolName:"pin.fill",accessibilityDescription:"PhotoPin")
        let image = symbol?.withSymbolConfiguration(.init(pointSize:15,weight:.medium)) ?? symbol
        image?.isTemplate = true
        item.button?.image = image
        item.button?.toolTip = "PhotoPin"
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        item.menu = menu
        statusPin = item
        menuNeedsUpdate(menu)
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        appendControls(to:menu,onPhoto:false,fromPin:true)
    }
    @objc private func toggleStatusPin() {
        showsPin.toggle()
        save()
        DispatchQueue.main.async { [weak self] in self?.updateStatusPin() }
    }
    func optionsMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        appendControls(to:menu, onPhoto:false)
        return menu
    }
    @objc func showOptions(_ sender: NSButton) {
        optionsMenu().popUp(positioning:nil,at:NSPoint(x:0,y:sender.bounds.maxY),in:sender)
    }
    func appendControls(to menu: NSMenu, onPhoto: Bool, fromPin: Bool = false) {
        func action(_ label: String, _ target: Selector, _ symbol: String, on: Bool = false,
                    enabled: Bool = true) {
            let item = menu.addItem(withTitle:label,action:target,keyEquivalent:"")
            item.target = self
            item.image = NSImage(systemSymbolName:symbol,accessibilityDescription:nil)
            item.state = on ? .on : .off
            item.isEnabled = enabled
        }
        if !onPhoto {
            menu.addItem(withTitle:"PhotoPin  ·  사진 \(items.count)장",action:nil,keyEquivalent:"").isEnabled = false
        }
        if onPhoto || fromPin { action("사진 추가…",#selector(welcome),"plus") }
        action("붙여넣기",#selector(pasteImage),"doc.on.clipboard",enabled:!state.loading)
        menu.addItem(.separator())
        if !onPhoto && !items.isEmpty {
            let parent = menu.addItem(withTitle:"맨 앞으로 가져오기",action:nil,keyEquivalent:"")
            parent.image = NSImage(systemSymbolName:"arrow.up.to.line",accessibilityDescription:nil)
            let choices = NSMenu()
            choices.autoenablesItems = false
            for (index, sticker) in items.enumerated() {
                let kind = sticker.player == nil ? "사진" : "GIF"
                let row = choices.addItem(withTitle:"\(kind) \(index + 1)",action:#selector(Sticker.toFront),keyEquivalent:"")
                row.target = sticker
                row.image = sticker.menuThumbnail
                row.state = sticker.floatsAboveApps ? .on : .off
            }
            parent.submenu = choices
        }
        if !onPhoto || items.count > 1 {
            action(editing ? "배치 완료" : "전체 배치 편집",#selector(toggleEditing),"arrow.up.and.down.and.arrow.left.and.right",enabled:!items.isEmpty)
        }
        action("모든 사진 위치 잠그기",#selector(toggleLock),"lock",on:lockRequested)
        action(hidden ? "모두 보이기" : "모두 숨기기",#selector(toggleVisibility),hidden ? "eye":"eye.slash",enabled:!items.isEmpty)
        menu.addItem(.separator())
        action("상태바에 핀 표시",#selector(toggleStatusPin),"pin.fill",on:showsPin)
        let login = SMAppService.mainApp.status
        action(login == .requiresApproval ? "로그인 항목 승인…" : "로그인할 때 열기",
               #selector(toggleLogin),"power",on:login == .enabled)
        action("PhotoPin 종료",#selector(quit),"xmark.circle",enabled:!state.loading)
    }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled: try service.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default:
                try service.register()
                if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
        } catch { alert("로그인 항목을 변경하지 못했어요",details:error.localizedDescription) }
    }
    @objc private func toggleLock() {
        lockRequested.toggle()
        if lockRequested && editing { endEditing() }
        else { refresh(); save() }
    }
    @objc private func toggleVisibility() {
        if editing { endEditing() }
        hidden.toggle()
        addPanel?.orderOut(nil)
        refresh()
        save()
    }
    @objc private func toggleEditing() { if editing { endEditing() } else { beginEditing() } }
    private func showBar() {
        if bar == nil { bar = arrangeBar(for:self) }
        guard let bar else { return }
        bar.level = controlLevel
        let area = NSScreen.currentFrame
        bar.setFrameOrigin(CGPoint(x:area.midX-bar.frame.width/2,y:area.maxY-bar.frame.height-18))
        bar.orderFrontRegardless()
    }
    func beginEditing(only ids: Set<UUID>? = nil) {
        guard !items.isEmpty else { return }
        addPanel?.orderOut(nil)
        hidden = false
        editingIDs = ids ?? Set(items.map { $0.pin.id })
        refresh()
        showBar()
    }
    func endEditing() {
        editingIDs.removeAll()
        bar?.orderOut(nil)
        refresh()
        save()
    }
    @objc func welcome() {
        if addPanel == nil { addPanel = AddWindow(app:self) }
        guard let addPanel else { return }
        addPanel.level = controlLevel
        if !addPanel.isVisible {
            let area = NSScreen.currentFrame
            addPanel.setFrameOrigin(CGPoint(x:area.midX-addPanel.frame.width/2,y:area.midY-addPanel.frame.height/2))
        }
        NSApp.activate(ignoringOtherApps:true)
        addPanel.makeKeyAndOrderFront(nil)
    }
    func pickFiles() {
        guard !state.loading else { return }
        let panel = NSOpenPanel()
        panel.level = controlLevel
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.prompt = "붙이기"
        panel.message = "바탕화면에 붙일 사진을 선택하세요."
        if panel.runModal() == .OK { add(panel.urls.map(InputImage.file)) }
    }
    @objc func pasteImage() {
        if !state.loading { add(InputImage.from(.general)) }
    }
    func add(_ sources: [InputImage]) {
        if state.loading || !writable { return }
        guard !sources.isEmpty else {
            alert("붙여넣을 사진이 없어요",details:"사진이나 이미지 파일을 복사한 뒤 다시 붙여넣어 주세요.")
            return
        }
        state.loading = true
        let area = NSScreen.currentFrame
        let count = items.count
        let shelf = self.shelf
        worker.async { [weak self] in
            var results: [(Pin,CGImage)] = []
            var failure: Error?
            for source in sources {
                autoreleasepool {
                    do {
                        let image = try source.decoded()
                        let id = UUID()
                        let gif = try source.animatedData()
                        try shelf.store(image,id:id)
                        do { try gif?.write(to:shelf.gifURL(id),options:.atomic) }
                        catch { try? shelf.erase(id); throw error }
                        let length = min(320, min(area.width,area.height)*0.36)
                        let offset = CGFloat((count+results.count)%8)*26
                        let rect = CGRect(x:area.midX+offset-40,y:area.midY-offset+40,width:0,height:0)
                        var pin = Pin(id:id,rect:Placement.resized(rect,aspect:CGFloat(image.width)/CGFloat(image.height),
                                                                 length:length,in:area))
                        pin.rounded = ![.first,.last,.premultipliedFirst,.premultipliedLast].contains(image.alphaInfo)
                        results.append((pin,image))
                    } catch { failure = error }
                }
            }
            let finished = results, problem = failure
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.state.loading = false
                for (pin,image) in finished { self.items.append(Sticker(pin,image:image,owner:self)) }
                if !finished.isEmpty {
                    self.beginEditing(only:Set(finished.map { $0.0.id }))
                    self.save()
                }
                if let problem { self.alert("사진 \(sources.count-finished.count)장을 추가하지 못했어요",details:problem.localizedDescription) }
            }
        }
    }
    func toggleCut(_ item: Sticker) {
        guard !item.busy, item.player == nil else { return }
        item.busy = true
        let id = item.pin.id, cut = !item.pin.cutout, shelf = self.shelf
        worker.async { [weak self,weak item] in
            let result = Result<CGImage,Error> {
                let original = try InputImage.file(shelf.url(id)).decoded()
                if !cut { return original }
                if let cached = try? InputImage.file(shelf.url(id,cutout:true)).decoded() { return cached }
                let output = try Pixels.removeBackground(original)
                try shelf.store(output,id:id,cutout:true)
                return output
            }
            DispatchQueue.main.async { [weak self,weak item] in
                guard let self, let item, self.items.contains(item) else { return }
                item.busy = false
                switch result {
                case .success(let image): item.replace(image,cutout:cut)
                case .failure(let error): self.alert("배경을 변경하지 못했어요",details:error.localizedDescription)
                }
            }
        }
    }
    enum Destination { case aboveApps, desktop, frontOfGroup }

    func move(_ item: Sticker, to destination: Destination) {
        guard let index = items.firstIndex(of:item) else { return }
        items.remove(at:index)
        switch destination {
        case .aboveApps:
            item.pin.alwaysOnTop = true
            items.append(item)
            hidden = false
            addPanel?.orderOut(nil)
            endEditing()
        case .desktop:
            item.pin.alwaysOnTop = nil
            items.insert(item,at:0)
            endEditing()
        case .frontOfGroup:
            items.append(item)
            refresh()
            save()
        }
    }
    func remove(_ item: Sticker) {
        guard !item.busy, let index = items.firstIndex(of:item) else { return }
        items.remove(at:index)
        do { try persist() }
        catch {
            items.insert(item,at:index)
            alert("사진을 떼지 못했어요",details:error.localizedDescription)
            return
        }
        item.player?.setPlaying(false)
        item.close()
        if editingIDs.remove(item.pin.id) != nil && !editing { endEditing() }
        do { try shelf.erase(item.pin.id) }
        catch { alert("사진 사본을 삭제하지 못했어요",details:error.localizedDescription) }
        if items.isEmpty { endEditing(); welcome() }
    }
    private func alert(_ title: String, details: String) {
        let message = NSAlert()
        message.messageText = title
        message.informativeText = details
        message.addButton(withTitle:"확인")
        NSApp.activate(ignoringOtherApps:true)
        message.window.level = .modalPanel
        message.runModal()
    }
}
