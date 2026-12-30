import AppKit
import Vision
import CoreImage
import ImageIO
import UniformTypeIdentifiers

enum PhotoFailure: LocalizedError {
    case format, subject, write, data
    var errorDescription: String? {
        switch self {
        case .format: return "사진을 읽지 못했어요. JPG, HEIC, PNG 등의 이미지 파일을 선택해 주세요."
        case .subject: return "피사체를 찾지 못했어요. 배경과 구분이 뚜렷한 사진으로 시도해 보세요."
        case .write: return "사진 사본을 저장하지 못했어요. 사용 가능한 공간을 확인해 주세요."
        case .data: return "저장된 배치를 열 수 없어 기존 파일을 그대로 보관했어요."
        }
    }
}

enum InputImage {
    case file(URL)
    case memory(Data)

    static func from(_ board: NSPasteboard) -> [InputImage] {
        let options: [NSPasteboard.ReadingOptionKey:Any] = [.urlReadingFileURLsOnly: true,
                                                            .urlReadingContentsConformToTypes: [UTType.image.identifier]]
        if let files = board.readObjects(forClasses: [NSURL.self], options: options) as? [URL], !files.isEmpty {
            return files.map(InputImage.file)
        }
        for type in [NSPasteboard.PasteboardType(UTType.gif.identifier), .png, .tiff, .init("public.jpeg"), .init("public.heic")] {
            if let data = board.data(forType: type) { return [.memory(data)] }
        }
        if let picture = NSImage(pasteboard: board), let data = picture.tiffRepresentation { return [.memory(data)] }
        return []
    }

    func animatedData() throws -> Data? {
        let data: Data
        switch self {
        case .memory(let contents): data = contents
        case .file(let url):
            guard url.isFileURL, let source = CGImageSourceCreateWithURL(url as CFURL,nil),
                  CGImageSourceGetType(source) as String? == UTType.gif.identifier,
                  CGImageSourceGetCount(source) > 1 else { return nil }
            data = try Data(contentsOf:url,options:.mappedIfSafe)
        }
        guard data.starts(with:[0x47,0x49,0x46]),
              let source = CGImageSourceCreateWithData(data as CFData,nil),
              CGImageSourceGetCount(source) > 1 else { return nil }
        return data
    }
    func decoded() throws -> CGImage {
        let source: CGImageSource?
        switch self {
        case .file(let url):
            guard url.isFileURL else { throw PhotoFailure.format }
            source = CGImageSourceCreateWithURL(url as CFURL, nil)
        case .memory(let data): source = CGImageSourceCreateWithData(data as CFData, nil)
        }
        let options: [CFString:Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 2560,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let source, let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              image.width > 0, image.height > 0 else { throw PhotoFailure.format }
        return image
    }
}

enum Pixels {
    static let context = CIContext(options: [.cacheIntermediates:false])
    static func png(_ image: CGImage) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data,UTType.png.identifier as CFString,1,nil)
            else { throw PhotoFailure.write }
        CGImageDestinationAddImage(destination,image,nil)
        guard CGImageDestinationFinalize(destination) else { throw PhotoFailure.write }
        return data as Data
    }
    static func removeBackground(_ original: CGImage) throws -> CGImage {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: original, options: [:])
        try handler.perform([request])
        guard let mask = request.results?.first, !mask.allInstances.isEmpty else { throw PhotoFailure.subject }
        let buffer = try mask.generateMaskedImage(ofInstances: mask.allInstances, from: handler,
                                                   croppedToInstancesExtent: true)
        let image = CIImage(cvPixelBuffer: buffer)
        guard let result = context.createCGImage(image, from: image.extent) else { throw PhotoFailure.subject }
        return result
    }
    // 피사체의 알파 채널을 넓혀 투명한 스티커의 윤곽을 따라 종이 테두리를 만든다.
    static func bordered(_ source: CGImage) -> CGImage {
        let input = CIImage(cgImage: source)
        let radius = max(1, (max(input.extent.width,input.extent.height) * 0.018).rounded())
        let bounds = input.extent.insetBy(dx: -radius-2,dy: -radius-2)
        let expanded = input.composited(over: CIImage.empty().cropped(to: bounds))
            .applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: radius])
        let white = CIImage(color: .white).cropped(to: bounds)
        let border = white.applyingFilter("CISourceInCompositing", parameters: [kCIInputBackgroundImageKey:expanded])
        return context.createCGImage(input.composited(over: border), from: bounds) ?? source
    }
}

struct Pin: Codable, Equatable {
    let id: UUID
    var rect: CGRect
    var cutout = false
    var outline = false
    var rounded = true
    var paused: Bool?
    // 이전 버전에서 저장한 사진은 기본 바탕화면 위치를 유지한다.
    var alwaysOnTop: Bool?
}

struct Layout: Codable, Equatable {
    var pins: [Pin] = []
    var locked = false
    var hidden = false
    // 1.0~1.2에는 이 값이 없으므로 nil이면 핀을 표시한다.
    var statusPinHidden: Bool?
}

struct Shelf {
    let folder: URL
    var manifest: URL { folder.appendingPathComponent("layout.json") }
    static var standard: Shelf {
        let support = FileManager.default.urls(for: .applicationSupportDirectory,in: .userDomainMask)[0]
        return Shelf(folder:support.appendingPathComponent("PhotoPin", isDirectory: true))
    }
    func url(_ id: UUID, cutout: Bool = false) -> URL {
        folder.appendingPathComponent(id.uuidString + (cutout ? "-cut.png" : ".png"))
    }
    func gifURL(_ id: UUID) -> URL {
        folder.appendingPathComponent(id.uuidString + ".gif")
    }
    func prepare() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }
    func save(_ layout: Layout) throws {
        try prepare()
        try JSONEncoder().encode(layout).write(to: manifest, options: .atomic)
    }
    func read() throws -> Layout {
        guard FileManager.default.fileExists(atPath: manifest.path) else { return Layout() }
        let layout = try JSONDecoder().decode(Layout.self,from:Data(contentsOf: manifest))
        guard Set(layout.pins.map(\.id)).count == layout.pins.count,
              layout.pins.allSatisfy({ $0.rect.width > 0 && $0.rect.height > 0 }) else { throw PhotoFailure.data }
        return layout
    }
    func store(_ image: CGImage, id: UUID, cutout: Bool = false) throws {
        try prepare()
        try Pixels.png(image).write(to: url(id,cutout:cutout), options: .atomic)
    }
    func erase(_ id: UUID) throws {
        for asset in [url(id),url(id,cutout:true),gifURL(id)] where FileManager.default.fileExists(atPath: asset.path) {
            try FileManager.default.removeItem(at: asset)
        }
    }
}

enum Placement {
    static func fit(_ rect: CGRect, in screen: CGRect) -> CGRect {
        let scale = min(1, screen.width/rect.width, screen.height/rect.height)
        let w = rect.width*scale, h = rect.height*scale
        let x = min(max(rect.minX, screen.minX), screen.maxX-w)
        let y = min(max(rect.minY, screen.minY), screen.maxY-h)
        return CGRect(x:x,y:y,width:w,height:h)
    }
    static func resized(_ rect: CGRect, aspect: CGFloat, length: CGFloat, in screen: CGRect,
                        topLeft: Bool = false) -> CGRect {
        let longest = max(64,min(length,max(screen.width,screen.height)))
        let w = longest * min(1,aspect), h = longest * min(1,1/aspect)
        let x = topLeft ? rect.minX : rect.midX-w/2
        let y = topLeft ? rect.maxY-h : rect.midY-h/2
        return fit(CGRect(x:x, y:y, width:w, height:h), in:screen)
    }
    static func closest(_ rect: CGRect, in screens: [CGRect]) -> CGRect {
        func distance(_ screen: CGRect) -> CGFloat {
            let x = max(0,screen.minX-rect.midX,rect.midX-screen.maxX)
            let y = max(0,screen.minY-rect.midY,rect.midY-screen.maxY)
            return x*x + y*y
        }
        return screens.min { distance($0) < distance($1) } ?? rect
    }
}
