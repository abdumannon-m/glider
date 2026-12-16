import CoreImage
import Foundation
import GliderCore
import VideoToolbox

// Paired microbenchmark starting from an already available synthetic BGRA buffer.
@main struct SurfaceTest {
    @MainActor static func main() throws {
        let context = CIContext(options:[.cacheIntermediates:false])
        let src = CIImage(contentsOf:URL(fileURLWithPath:"bench/screens/00.png"))!
        var buffer: CVPixelBuffer?
        let w = Int(src.extent.width), h = Int(src.extent.height)
        let attrs = [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary
        precondition(CVPixelBufferCreate(nil,w,h,kCVPixelFormatType_32BGRA,attrs,&buffer) == kCVReturnSuccess)
        let pixel = buffer!
        context.render(src,to:pixel)
        let mapping = ScreenMapping(displayX:0,displayY:0,displayWidth:Double(w),displayHeight:Double(h),imageWidth:w,imageHeight:h)
        print("round,version,ms,jpeg_bytes")
        for round in 0...60 {
            var signatures = [[UInt8]]()
            for fast in (round%2 == 0 ? [true,false]:[false,true]) {
                try autoreleasepool {
                    let start = ProcessInfo.processInfo.systemUptime
                    let image: CGImage
                    if fast {
                        var output:CGImage?
                        precondition(VTCreateCGImageFromCVPixelBuffer(pixel,options:nil,imageOut:&output) == noErr)
                        image = output!
                    } else {
                        let ci = CIImage(cvPixelBuffer:pixel)
                        image = context.createCGImage(ci,from:ci.extent)!
                    }
                    let crop = try Frame(mapping:mapping,image:image,display:0).crop(CGRect(x:100,y:60,width:640,height:440))
                    let count = crop.jpeg!.count
                    let ms = (ProcessInfo.processInfo.systemUptime-start)*1000
                    precondition(crop.image.width == 640 && crop.image.height == 440 && count > 0)
                    signatures.append(crop.fingerprint(around:nil))
                    print("\(round),\(fast ? "0.4" : "0.3"),\(ms),\(count)")
                }
            }
            precondition(!signatures[0].isEmpty && signatures[0].count == signatures[1].count)
            let mean = zip(signatures[0],signatures[1]).map{abs(Int($0)-Int($1))}.reduce(0,+)
            precondition(Double(mean)/Double(signatures[0].count) < 5.0, "Mismatched output")
        }
    }
}
