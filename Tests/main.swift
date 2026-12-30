import AppKit
import SwiftUI
import ImageIO
import UniformTypeIdentifiers

func check(_ condition: Bool,_ detail: String) {
    if !condition { fputs("FAIL  \(detail)\n",stderr); exit(1) }
    print("PASS  \(detail)")
}
func waitUntil(_ condition: () -> Bool) {
    let until = Date(timeIntervalSinceNow: 10)
    while !condition(), Date() < until { RunLoop.main.run(until:Date(timeIntervalSinceNow:0.03)) }
    check(condition(),"이미지 처리 완료")
}
let out = URL(fileURLWithPath:CommandLine.arguments[1], isDirectory:true)
func snapshot(_ view: NSView,_ name: String) throws {
    view.layoutSubtreeIfNeeded()
    let rep = view.bitmapImageRepForCachingDisplay(in:view.bounds)!
    view.cacheDisplay(in:view.bounds,to:rep)
    try rep.representation(using:.png,properties:[:])!.write(to:out.appendingPathComponent(name+".png"))
}
let application = NSApplication.shared
application.setActivationPolicy(.accessory)
application.finishLaunching()
let fixture = out.appendingPathComponent("PhotoPin.iconset/icon_512x512.png")
let stickerImage = try InputImage.file(fixture).decoded()
let stickerData = try Pixels.png(stickerImage)
let shelf = Shelf(folder:out.appendingPathComponent("test-\(UUID().uuidString)"))
let manager = PhotoApp(shelf:shelf)
let board = NSPasteboard.withUniqueName()
board.setData(stickerData,forType:.png)
let pasted = InputImage.from(board)
check(pasted.count == 1,"별도 클립보드에서 PNG 복사")
board.clearContents()
board.writeObjects([fixture as NSURL])
let fileInputs = InputImage.from(board)
check(fileInputs.count == 1,"Finder 파일 URL 붙여넣기")
board.releaseGlobally()
let restoredPixels = try pasted.first!.decoded()
check(restoredPixels.width == 512 && restoredPixels.height == 512,"PNG 해상도")
let rep = NSBitmapImageRep(cgImage:restoredPixels)
check(rep.colorAt(x:0,y:0)!.alphaComponent == 0 && rep.colorAt(x:256,y:256)!.alphaComponent > 0.98,"PNG 투명도 유지")
let outlined = Pixels.bordered(stickerImage)
check(outlined.width > stickerImage.width, "흰색 윤곽선 영역 확장")
try Pixels.png(outlined).write(to:out.appendingPathComponent("outline.png"))
let screen = CGRect(x:-1440,y:0,width:1440,height:900)
let rect = Placement.resized(CGRect(x:-200,y:800,width:320,height:160),aspect:2,length:680,in:screen)
check(screen.contains(rect) && rect.width == rect.height*2,"보조 모니터에서 화면 이탈 방지와 비율 유지")
check(Placement.closest(rect,in:[CGRect(x:0,y:0,width:1440,height:900),screen]) == screen,"다중 모니터 선택")
let jpeg = rep.representation(using:.jpeg,properties:[:])!
let picture = try InputImage.memory(jpeg).decoded()
check(picture.width == 512,"일반 사진 JPEG 읽기")
let window = AddWindow(app:manager)
let panel = window.contentView!
window.orderFrontRegardless()
RunLoop.main.run(until:Date(timeIntervalSinceNow:0.25))
try snapshot(panel,"welcome")
check(panel.bounds.width >= 430 && panel.bounds.height > 370,"사진 추가 화면")
window.orderOut(nil)
let strip = arrangeBar(for:manager)
strip.orderFrontRegardless()
RunLoop.main.run(until:Date(timeIntervalSinceNow:0.1))
try snapshot(strip.contentView!,"bar")
strip.orderOut(nil)
manager.add(pasted + [.memory(jpeg)])
waitUntil { !manager.state.loading }
check(manager.editing && manager.items.count == 2 && manager.items.allSatisfy { $0.isVisible && $0.level == .normal },"여러 장 동시 추가 및 배치 모드")
let pin = manager.items.first!
pin.setFrameOrigin(CGPoint(x:NSScreen.currentFrame.minX+40,y:NSScreen.currentFrame.minY+70))
pin.resize(192,origin:pin.frame)
manager.move(pin,to:.frontOfGroup)
check(manager.items.last === pin && abs(pin.frame.width-192)<1,"위치, 크기 및 겹침 순서 변경")
try snapshot(pin.contentView!,"selected")
func choose(_ menu: NSMenu,_ title: String) {
    let i = menu.indexOfItem(withTitle:title)
    check(i >= 0 && menu.items[i].isEnabled, "메뉴 실행 가능 · \(title)")
    menu.performActionForItem(at:i)
}
let contextMenu = pin.menuForPhoto()
let titles = contextMenu.items.map(\.title)
check(["사진 추가…","붙여넣기","전체 배치 편집","모두 숨기기","모든 사진 위치 잠그기","PhotoPin 종료"].allSatisfy {
    titles.contains($0) || ($0 == "전체 배치 편집" && titles.contains("배치 완료"))
}, "우클릭만으로 추가, 편집, 숨기기, 잠금, 종료 접근")
check(titles.contains("로그인할 때 열기") || titles.contains("로그인 항목 승인…"),"우클릭으로 로그인 설정 접근")
choose(contextMenu,"맨 뒤로 보내기 (바탕화면)")
check(!manager.editing && manager.items.first === pin && !pin.hasShadow && pin.level == Sticker.desktopLevel,"맨 뒤로 보내기가 편집을 끝내고 바탕화면으로 이동")
try snapshot(pin.contentView!,"desktop")
choose(pin.menuForPhoto(),"이 사진 배치 편집")
check(pin.editing && manager.items.last?.level == Sticker.desktopLevel,"해당 사진만 편집")
manager.endEditing()
choose(pin.menuForPhoto(),"모든 사진 위치 잠그기")
check(pin.locked && !pin.ignoresMouseEvents,"잠근 뒤에도 우클릭 가능")
choose(pin.menuForPhoto(),"모든 사진 위치 잠그기")
check(!pin.locked,"우클릭으로 잠금 해제")
choose(pin.menuForPhoto(),"모두 숨기기")
check(manager.items.allSatisfy { !$0.isVisible },"전체 숨기기")
choose(manager.optionsMenu(),"모두 보이기")
check(manager.items.allSatisfy { $0.isVisible },"추가 창 메뉴에서 다시 표시")
manager.move(pin,to:.frontOfGroup)
check(manager.items.allSatisfy { $0.level.rawValue < NSWindow.Level.normal.rawValue && $0.isVisible },"일반 윈도우 뒤에서 사진 유지")
let layout = try shelf.read()
check(layout.pins.count == 2 && layout.pins.last?.id == pin.pin.id && layout.pins.last?.rect == pin.frame,"배치 및 순서 저장")
manager.items.forEach { $0.orderOut(nil) }
let again = PhotoApp(shelf:shelf)
try again.restore()
check(again.items.map { $0.record() } == layout.pins,"앱 다시 열 때 배치 복원")
let copy = again.items.last!
check(again.statusPin?.button?.image?.isTemplate == true,"기본 압정 아이콘 생성 및 다크 모드 대응")
if let button = again.statusPin?.button { try snapshot(button,"status-pin") }
let statusMenu = again.statusPin!.menu!
again.menuNeedsUpdate(statusMenu)
check(statusMenu.item(withTitle:"사진 추가…") != nil && statusMenu.item(withTitle:"상태바에 핀 표시")?.state == .on,"핀 메뉴 사진 추가와 표시 체크")
choose(statusMenu,"상태바에 핀 표시")
waitUntil { again.statusPin == nil }
let disabledLayout = try shelf.read()
check(disabledLayout.statusPinHidden == true && disabledLayout.pins == layout.pins,"핀 숨김 저장 및 사진 배치 보존")
choose(copy.menuForPhoto(),"상태바에 핀 표시")
waitUntil { again.statusPin?.button?.image != nil }
let enabledLayout = try shelf.read()
check(enabledLayout.statusPinHidden != true && enabledLayout.pins == layout.pins,"우클릭으로 핀 복구 및 사진 배치 보존")
let saved = try InputImage.file(shelf.url(copy.pin.id)).decoded()
let alpha = NSBitmapImageRep(cgImage:saved)
check(alpha.colorAt(x:0,y:0)!.alphaComponent == 0,"저장 후 투명 배경 복원")
copy.replace(outlined,cutout:true)
check(copy.pin.cutout && !copy.pin.outline,"배경 제거 시 임의의 테두리 없음")
again.toggleCut(copy)
waitUntil { !copy.busy }
check(!copy.pin.cutout && !copy.pin.outline,"배경 복원")
again.remove(copy)
check(!FileManager.default.fileExists(atPath:shelf.url(copy.pin.id).path) && FileManager.default.fileExists(atPath:fixture.path),"사진 떼기 시 사본만 삭제")
let single = again.items[0]
let singleRect = single.frame
again.beginEditing()
choose(single.menuForPhoto(),"맨 앞으로 가져오기")
check(single.isVisible && single.level == .floating && !again.editing && single.frame == singleRect,
      "한 장일 때 편집 표시 없이 일반 앱 위에 배치")
check(single.menuForPhoto().item(withTitle:"맨 앞으로 가져오기")?.state == .on, "선택된 창 상태 표시")
choose(single.menuForPhoto(),"모두 숨기기")
check(!single.isVisible,"앞에 고정한 사진 숨기기")
let picker = again.optionsMenu().item(withTitle:"맨 앞으로 가져오기")!.submenu!
check(picker.items.count == 1 && picker.items.first?.image != nil,"사진 추가 창에서 미리보기 선택")
choose(picker,"사진 1")
check(single.isVisible && single.level == .floating,"가려진 사진을 앞으로 복구")
again.beginEditing()
again.endEditing()
check(single.level == .floating,"배치 완료 후 앞에 고정 유지")
again.beginEditing()
choose(single.menuForPhoto(),"맨 뒤로 보내기 (바탕화면)")
check(!again.editing && single.level == Sticker.desktopLevel && single.isVisible,"한 장일 때도 맨 뒤로 보내기")
again.add(pasted)
waitUntil { !again.state.loading }
check(single.level == Sticker.desktopLevel && again.items.last?.editing == true,"추가할 때 기존 사진이 바탕화면에 남음")
again.endEditing()
again.items.forEach { $0.orderOut(nil) }
do {
    let image = try Pixels.removeBackground(picture)
    try Pixels.png(image).write(to:out.appendingPathComponent("vision.png"))
    check(image.width > 0 && image.height > 0,"Vision 이미지 분리")
} catch { print("Vision test: \(error.localizedDescription)") }
// 실제 애니메이션 데이터를 인코딩하고 앱의 파일·클립보드 양쪽 경로를 확인한다.
let bytes = NSMutableData()
let gif = CGImageDestinationCreateWithData(bytes,UTType.gif.identifier as CFString,2,nil)!
let background = CIImage(color:.white).cropped(to:CGRect(x:0,y:0,width:512,height:512))
let blank = Pixels.context.createCGImage(background,from:background.extent)!
for (frame,duration) in [(stickerImage,0.12),(blank,0.32)] {
    let metadata: [CFString:Any] = [kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFDelayTime:duration]]
    CGImageDestinationAddImage(gif,frame,metadata as CFDictionary)
}
check(CGImageDestinationFinalize(gif),"2프레임 GIF 생성")
let gifInput = shelf.folder.appendingPathComponent("input.gif")
try (bytes as Data).write(to:gifInput)
let recovered = try InputImage.file(gifInput).animatedData()
check(recovered == bytes as Data,"GIF 파일 원본 보존")
let gifBoard = NSPasteboard.withUniqueName()
gifBoard.setData(stickerData,forType:.png)
gifBoard.setData(bytes as Data,forType:.init(UTType.gif.identifier))
let gifInputs = InputImage.from(gifBoard)
gifBoard.releaseGlobally()
let animated = try gifInputs.first?.animatedData()
check(animated == bytes as Data,"정지 PNG보다 GIF 클립보드 데이터 우선")
again.add(gifInputs)
waitUntil { !again.state.loading }
let animatedWindow = again.items.last!
check(animatedWindow.player != nil,"GIF 재생기 연결")
let anim = animatedWindow.player!
waitUntil { anim.index == 1 }
check(abs(anim.delay - 0.32) < 0.01,"각 프레임의 재생 시간 적용")
choose(animatedWindow.menuForPhoto(),"GIF 일시 정지")
check(!anim.playing && animatedWindow.pin.paused == true,"GIF 일시 정지 적용")
choose(animatedWindow.menuForPhoto(),"GIF 재생")
waitUntil { anim.index == 0 }
check(anim.playing && abs(anim.delay - 0.12) < 0.01,"GIF 반복 재생")
again.endEditing()
let oldLayout = try shelf.read()
check(oldLayout.pins.allSatisfy { $0.alwaysOnTop == nil }, "이전 형식의 배치는 바탕화면 유지")
let menu = again.statusPin!.menu!
again.menuNeedsUpdate(menu)
let choices = menu.item(withTitle:"맨 앞으로 가져오기")!.submenu!
choose(choices,"GIF \(again.items.count)")
check(animatedWindow.level == .floating && anim.playing && single.level == Sticker.desktopLevel,
      "상태바에서 선택한 GIF만 일반 창 위에서 재생")
choose(single.menuForPhoto(),"맨 앞으로 가져오기")
choose(single.menuForPhoto(),"맨 뒤로 보내기 (바탕화면)")
check(single.level == Sticker.desktopLevel && animatedWindow.level == .floating,
      "한 사진만 바탕화면으로 되돌릴 때 다른 GIF의 고정 유지")
again.items.forEach { $0.applyMode(show:false) }
check(!anim.playing,"숨긴 GIF 재생 중지")
let replay = PhotoApp(shelf:shelf)
try replay.restore()
let reloaded = replay.items.last!
check(reloaded.pin.id == animatedWindow.pin.id && reloaded.player?.playing == true,"앱 재시작 후 GIF 복구")
check(reloaded.level == .floating && replay.items.dropLast().allSatisfy { $0.level == Sticker.desktopLevel },
      "재실행 시 앞에 둔 GIF와 바탕화면 사진 각각 복원")
choose(reloaded.menuForPhoto(),"맨 뒤로 보내기 (바탕화면)")
let backLayout = try shelf.read()
check(reloaded.level == Sticker.desktopLevel && backLayout.pins.allSatisfy { $0.alwaysOnTop == nil },
      "맨 뒤로 보내면 앞에 고정 설정 해제 및 저장")
let storedGIF = shelf.gifURL(reloaded.pin.id)
replay.remove(reloaded)
check(!FileManager.default.fileExists(atPath:storedGIF.path) && FileManager.default.fileExists(atPath:gifInput.path),"삭제 시 GIF 사본만 정리")
replay.items.forEach { $0.orderOut(nil) }
try FileManager.default.removeItem(at:shelf.folder)
print("완료")
