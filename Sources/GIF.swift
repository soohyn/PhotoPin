import AppKit
import ImageIO
import UniformTypeIdentifiers

// 모든 프레임을 비트맵으로 펼치지 않고, 다음에 그릴 프레임만 순서대로 읽는다.
final class GIFPlayer {
    private let source: CGImageSource
    private let count: Int
    private(set) var index = 0
    private var timer: Timer?
    private let display: (CGImage) -> Void
    var playing: Bool { timer != nil }

    init?(url: URL, display: @escaping (CGImage) -> Void) {
        guard FileManager.default.fileExists(atPath:url.path),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetType(source) as String? == UTType.gif.identifier,
              CGImageSourceGetCount(source) > 1 else { return nil }
        self.source = source
        count = CGImageSourceGetCount(source)
        self.display = display
    }
    var delay: TimeInterval {
        let info = CGImageSourceCopyPropertiesAtIndex(source,index,nil) as? [CFString:Any]
        let gif = info?[kCGImagePropertyGIFDictionary] as? [CFString:Any]
        let value = (gif?[kCGImagePropertyGIFUnclampedDelayTime] ?? gif?[kCGImagePropertyGIFDelayTime]) as? NSNumber
        let duration = value?.doubleValue ?? 0.1
        return duration > 0 ? max(0.01,duration) : 0.1
    }
    func setPlaying(_ enabled: Bool) {
        if !enabled {
            timer?.invalidate()
            timer = nil
            return
        }
        guard timer == nil else { return }
        let timer = Timer(timeInterval:delay,repeats:false) { [weak self] _ in self?.advance() }
        self.timer = timer
        RunLoop.main.add(timer,forMode:.common)
    }
    private func advance() {
        guard timer != nil else { return }
        timer = nil
        index = (index+1) % count
        let options: [CFString:Any] = [kCGImageSourceCreateThumbnailFromImageAlways:true,
                                     kCGImageSourceThumbnailMaxPixelSize: 2560,
                                     kCGImageSourceShouldCache:false]
        guard let next = CGImageSourceCreateThumbnailAtIndex(source,index,options as CFDictionary) else { return }
        display(next)
        setPlaying(true)
    }
    deinit { timer?.invalidate() }
}
