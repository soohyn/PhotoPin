import AppKit

let folder = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
for dim in [16,32,128,256,512] {
    for scale in [1,2] {
        let pixels = dim*scale
        let image = Artwork.icon(CGFloat(pixels))
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:pixels,pixelsHigh:pixels,
                                   bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,
                                   colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:rep)
        image.draw(in:NSRect(x:0,y:0,width:pixels,height:pixels))
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scale == 1 ? "" : "@2x"
        let filename = "icon_\(dim)x\(dim)\(suffix).png"
        try rep.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent(filename))
    }
}
