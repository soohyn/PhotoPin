import AppKit

enum Artwork {
    // 모든 도형은 왼쪽 위가 원점인 좌표계에서 그린다.
    private static func color(_ value: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(value >> 16 & 255)/255, green: CGFloat(value >> 8 & 255)/255,
                blue: CGFloat(value & 255)/255, alpha: 1)
    }
    private static func group(_ block: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        block()
        NSGraphicsContext.restoreGraphicsState()
    }
    private static func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat,
                             _ radius: CGFloat, _ hex: Int) {
        color(hex).setFill()
        NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: radius, yRadius: radius).fill()
    }
    private static func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ hex: Int) {
        color(hex).setFill()
        NSBezierPath(ovalIn: NSRect(x: x-r,y: y-r,width: r*2,height: r*2)).fill()
    }
    private static func polygon(_ points: [(CGFloat, CGFloat)], _ hex: Int) {
        let path = NSBezierPath()
        for (i,p) in points.enumerated() {
            let point = NSPoint(x: p.0, y: p.1)
            if i == 0 { path.move(to: point) } else { path.line(to: point) }
        }
        path.close()
        color(hex).setFill()
        path.fill()
    }
    private static func shadow(_ opacity: CGFloat, _ size: CGFloat) {
        let shadow = NSShadow()
        shadow.shadowColor = color(0x311b2a).withAlphaComponent(opacity)
        shadow.shadowBlurRadius = size
        shadow.shadowOffset = NSSize(width: 0,height: -size*0.55)
        shadow.set()
    }
    private static func photo(_ cx: CGFloat,_ cy: CGFloat,_ degrees: CGFloat,_ zoom: CGFloat,_ kind: Int) {
        group {
            var transform = AffineTransform()
            transform.translate(x: cx, y: cy)
            transform.rotate(byDegrees: degrees)
            transform.scale(zoom)
            transform.translate(x: -50, y: -55)
            (transform as NSAffineTransform).concat()
            group { shadow(0.24, 7 * zoom); rect(0,0,100,110,6,0xfffefa) }
            NSBezierPath(roundedRect: NSRect(x: 6,y: 6,width: 88,height: 87), xRadius: 2, yRadius: 2).addClip()
            switch kind {
            case 1:
                rect(0,0,100,100,0,0xffb8a0)
                dot(52,45,24,0xffefa7)
                rect(0,51,100,50,0,0xf68464)
                for i in 0..<6 { rect(32+CGFloat(i*2),54+CGFloat(i*5),36-CGFloat(i*4),1.7,1,0xffdc94) }
                polygon([(0,55),(16,60),(24,68),(48,72),(69,94),(0,94)],0xa04f59)
                polygon([(0,70),(16,73),(47,94),(0,94)],0x663953)
            case 2:
                rect(0,0,100,100,0,0xffcd4d)
                rect(49,50,4,50,2,0x3c7858)
                polygon([(51,84),(56,72),(78,65),(74,76),(65,82)],0x357359)
                for i in 0..<9 {
                    group {
                        var t = AffineTransform()
                        t.translate(x: 51, y: 45); t.rotate(byDegrees: CGFloat(40*i)); (t as NSAffineTransform).concat()
                        rect(-7.4,-33,14.8,29,7.4,0xfff9e9)
                    }
                }
                dot(51,45,10,0xed572f)
            default:
                let sky = NSGradient(starting: color(0x5baff6), ending: color(0xc6eeff))!
                sky.draw(in: NSRect(x: 0, y: 0, width: 100, height: 75), angle: 90)
                dot(70,30,11,0xffefae)
                rect(6,31,24,4,2,0xebfaff); rect(16,28,10,4,2,0xebfaff)
                polygon([(0,81),(41,28),(52,44),(62,40),(96,77),(96,96),(0,96)],0x3566b2)
                polygon([(26,47),(41,28),(52,44),(42,40),(37,45),(35,41)],0xf3f9ff)
                polygon([(0,49),(22,56),(40,67),(72,73),(100,96),(0,96)],0x72b769)
                polygon([(0,90),(30,78),(64,69),(86,55),(100,52),(100,96),(0,96)],0x136863)
                for (x,y) in [(62,82),(73,80),(81,86),(54,88),(32,69),(23,67),(16,73)] {
                    dot(CGFloat(x),CGFloat(y),1.45,0xffdc66)
                }
            }
        }
    }
    private static func pin(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
        group {
            shadow(0.34,r*0.42)
            dot(x,y+r*0.1,r,0xb9331e)
            dot(x,y,r,0xff5537)
            dot(x-r*0.29,y-r*0.38,r*0.23,0xffbaa2)
        }
    }
    static func stack() -> NSImage {
        NSImage(size: NSSize(width: 262,height: 150), flipped: true) { _ in
            photo(73,81,-15,0.91,1)
            photo(189,80,14,0.91,2)
            photo(131,74,-4,1,0)
            pin(131,19,9)
            return true
        }
    }
    static func icon(_ size: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: true) { _ in
            group {
                var t = AffineTransform()
                t.scale(size/1024); (t as NSAffineTransform).concat()
                let tile = NSBezierPath(roundedRect: NSRect(x: 100,y: 99,width: 824,height: 824), xRadius: 188,yRadius: 188)
                group { shadow(0.25,size * 0.025); color(0xffb334).setFill(); tile.fill() }
                tile.addClip()
                NSGradient(starting:color(0xffdb78),ending:color(0xff9b43))!.draw(in: tile, angle: 90)
                photo(512,540,-9,5.65,0)
                pin(525,253,81)
            }
            return true
        }
    }
}
