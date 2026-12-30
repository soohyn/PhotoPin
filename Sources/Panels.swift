import SwiftUI
import AppKit

final class DropTarget: NSView {
    var hover: (Bool) -> Void = { _ in }
    var receive: ([InputImage]) -> Void = { _ in }
    override init(frame frameRect: NSRect) {
        super.init(frame:frameRect)
        registerForDraggedTypes([.fileURL,.init("com.compuserve.gif"),.png,.tiff,.init("public.jpeg"),.init("public.heic")])
    }
    required init?(coder: NSCoder) { nil }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        hover(true)
        return .copy
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { hover(false) }
    override func draggingEnded(_ sender: NSDraggingInfo) { hover(false) }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { true }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        hover(false)
        let inputs = InputImage.from(sender.draggingPasteboard)
        DispatchQueue.main.async { [receive] in receive(inputs) }
        return !inputs.isEmpty
    }
}

private struct DropArea: NSViewRepresentable {
    @Binding var active: Bool
    let receive: ([InputImage]) -> Void
    func makeNSView(context: Context) -> DropTarget { DropTarget(frame:.zero) }
    func updateNSView(_ view: DropTarget, context: Context) {
        view.hover = { active = $0 }
        view.receive = receive
    }
}

private let ink = Color(red:0.16,green:0.36,blue:0.91)
private struct SoftButton: ButtonStyle {
    var primary = false
    var height: CGFloat = 42
    @Environment(\.colorScheme) var scheme
    func makeBody(configuration: Configuration) -> some View {
        let background = primary ? ink : Color.primary.opacity(scheme == .light ? 0.055 : 0.12)
        configuration.label
            .font(.system(size:14,weight:.semibold))
            .frame(maxWidth:.infinity).frame(height:height)
            .foregroundStyle(primary ? Color.white : Color.primary)
            .background(background,in:RoundedRectangle(cornerRadius:11))
            .overlay(RoundedRectangle(cornerRadius:11).fill(Color.black.opacity(configuration.isPressed ? 0.15 : 0)))
            .contentShape(Rectangle())
    }
}

final class ImportState: ObservableObject {
    @Published var loading = false
    @Published var over = false
}

private struct OptionsButton: NSViewRepresentable {
    let app: PhotoApp
    func makeNSView(context: Context) -> NSButton {
        let image = NSImage(systemSymbolName:"ellipsis.circle",accessibilityDescription:"PhotoPin 설정")!
        let button = NSButton(image:image,target:app,action:#selector(PhotoApp.showOptions(_:)))
        button.isBordered = false
        button.toolTip = "사진 관리 및 설정"
        button.imageScaling = .scaleProportionallyUpOrDown
        return button
    }
    func updateNSView(_ button: NSButton,context: Context) {}
}

struct WelcomeView: View {
    @ObservedObject var state: ImportState
    let app: PhotoApp
    private var over: Bool { state.over }
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:6) {
                Image(systemName:"photo.on.rectangle.angled").font(.system(size:14,weight:.semibold)).foregroundStyle(ink)
                Text("PhotoPin").font(.system(size:15,weight:.bold,design:.rounded))
            }.frame(maxWidth:.infinity).frame(height:48)
                .overlay(alignment:.trailing) { OptionsButton(app:app).frame(width:21,height:21) }
            VStack(spacing:0) {
                Image(nsImage: Artwork.stack()).resizable().frame(width:242,height:139)
                    .scaleEffect(over ? 1.065 : 1)
                    .rotationEffect(.degrees(over ? -3 : 0))
                    .animation(.easeOut(duration:0.16),value:over)
                Text(state.loading ? "사진을 준비하고 있어요" : over ? "여기에 놓으세요" : "사진을 여기로 끌어오세요")
                    .font(.system(size:20,weight:.bold))
                    .padding(.top,6)
                if state.loading {
                    ProgressView().controlSize(.small).frame(height:19).padding(.top,8)
                } else {
                    Text("사진과 움직이는 GIF를 한 번에 붙일 수 있어요.")
                        .font(.system(size:13)).foregroundStyle(.secondary).padding(.top,8)
                }
            }
            .frame(maxWidth:.infinity).frame(height:248)
            .background {
                let dark = scheme == .dark
                let box = RoundedRectangle(cornerRadius:18,style:.continuous)
                box.fill(over ? ink.opacity(0.12) : (dark ? Color.white.opacity(0.045) : Color(red:0.953,green:0.966,blue:0.994)))
                Canvas { context, size in
                    for x in stride(from: CGFloat(12),to:size.width-6,by:16) {
                        for y in stride(from: CGFloat(12),to:size.height*0.61,by:16) {
                            context.fill(Path(ellipseIn:CGRect(x:x,y:y,width:1.7,height:1.7)),
                                         with:.color(.primary.opacity(0.11)))
                        }
                    }
                }.mask(LinearGradient(colors:[.black,.black,.clear],startPoint:.top,endPoint:.init(x:0.5,y:0.67)))
                box.strokeBorder(over ? ink : Color.secondary.opacity(0.36),style:StrokeStyle(lineWidth:over ? 2 : 1.1,dash:[5,5]))
            }
            .overlay { DropArea(active:$state.over, receive:app.add) }
            HStack(spacing:10) {
                Button { app.pickFiles() } label: { Label("사진 선택…",systemImage:"folder") }
                    .buttonStyle(SoftButton(primary:true))
                Button { app.pasteImage() } label: {
                    HStack(spacing:7) {
                        Image(systemName:"doc.on.clipboard")
                        Text("붙여넣기")
                        Text("⌘V").font(.system(size:11,weight:.medium)).opacity(0.65)
                    }
                }.buttonStyle(SoftButton())
            }.disabled(state.loading).padding(.top,16)
            HStack(spacing:5) {
                Image(systemName:"cursorarrow.click")
                Text("사진을 우클릭하면 사진 추가, 배경 제거, 설정을 할 수 있어요.")
            }.font(.system(size:12)).foregroundStyle(.secondary).frame(height:50)
        }.padding(.horizontal,20).frame(width:434)
            .background(scheme == .dark ? Color(white:0.13) : Color.white)
    }
}

struct ArrangeView: View {
    let app: PhotoApp
    var body: some View {
        HStack(spacing:13) {
            Button { app.welcome() } label: { Image(systemName:"plus").font(.system(size:14,weight:.semibold)) }
                .buttonStyle(SoftButton(height:34)).frame(width:34).help("사진 추가")
            VStack(alignment:.leading,spacing:3) {
                Text("드래그로 이동 · 모서리로 크기 조절").font(.system(size:13,weight:.semibold))
                Text("우클릭으로 배경 제거 및 꾸미기").font(.system(size:12)).foregroundStyle(.secondary)
            }
            Button("바탕화면에 붙이기") { app.endEditing() }
                .buttonStyle(SoftButton(primary:true,height:35)).frame(width:138)
        }.padding(.vertical,11).padding(.horizontal,12)
            .background(.regularMaterial,in:RoundedRectangle(cornerRadius:17))
    }
}

final class AddWindow: NSPanel {
    weak var app: PhotoApp?
    override func sendEvent(_ event: NSEvent) {
        if let app, let contentView,
           event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control)) {
            NSMenu.popUpContextMenu(app.optionsMenu(),with:event,for:contentView)
            return
        }
        super.sendEvent(event)
    }
    override var canBecomeKey: Bool { true }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command {
            if event.charactersIgnoringModifiers == "v" { app?.pasteImage(); return true }
            if event.charactersIgnoringModifiers == "q" && app?.state.loading != true { NSApp.terminate(nil); return true }
            if event.charactersIgnoringModifiers == "w" { orderOut(nil); return true }
        }
        return super.performKeyEquivalent(with:event)
    }
    override func cancelOperation(_ sender: Any?) { orderOut(nil) }
    init(app: PhotoApp) {
        let view = NSHostingView(rootView:WelcomeView(state:app.state,app:app))
        super.init(contentRect:CGRect(origin:.zero,size:view.fittingSize),
                   styleMask:[.titled,.closable,.fullSizeContentView],backing:.buffered,defer:false)
        self.app = app
        title = "PhotoPin"
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        level = .normal
        contentView = view
        center()
    }
}

func arrangeBar(for app: PhotoApp) -> NSPanel {
    let view = NSHostingView(rootView: ArrangeView(app:app))
    let size = view.fittingSize
    let panel = NSPanel(contentRect:CGRect(origin:.zero,size:size), styleMask:[.borderless,.nonactivatingPanel],
                        backing:.buffered,defer:false)
    panel.contentView = view
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.isMovableByWindowBackground = true
    panel.level = .normal
    panel.collectionBehavior = [.canJoinAllSpaces,.ignoresCycle,.fullScreenNone]
    return panel
}
