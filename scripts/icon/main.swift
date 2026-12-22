// Draws the app icon from AppMark in Style.swift. From the project folder:
//   swiftc -o "$TMPDIR/audiobooks-icon" Audiobooks/Style.swift scripts/icon/main.swift && "$TMPDIR/audiobooks-icon"
import SwiftUI
import UniformTypeIdentifiers

let s = 1024
let image = MainActor.assumeIsolated { ImageRenderer(content: AppMark(size: 1024, corner: 0)).cgImage! }      // iOS rounds the corners itself
// App icons have no transparency: redraw without the alpha channel.
let ctx = CGContext(data: nil, width: s, height: s, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
ctx.draw(image, in: CGRect(x: 0, y: 0, width: s, height: s))
let url = URL(fileURLWithPath: "Audiobooks/Assets.xcassets/AppIcon.appiconset/icon.png")
let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
precondition(CGImageDestinationFinalize(dest))
