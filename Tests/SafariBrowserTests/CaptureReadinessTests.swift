import XCTest
import ImageIO
import UniformTypeIdentifiers
@testable import SafariBrowser

final class CaptureReadinessTests: XCTestCase {
    func testUnchangedBoundsOnlySkipTheResizeWhenPageIsReady() {
        let rect = CGRect(x:0,y:0,width:1040,height:720)
        XCTAssertTrue(ScreenshotCommand.unneededResize(rect, width:1040,height:720, ready:true))
        XCTAssertFalse(ScreenshotCommand.unneededResize(nil, width:1040,height:720, ready:true))
        XCTAssertFalse(ScreenshotCommand.unneededResize(rect, width:1040,height:720, ready:false))
        XCTAssertFalse(ScreenshotCommand.unneededResize(rect.offsetBy(dx:1,dy:0), width:1040,height:720, ready:true))
        XCTAssertFalse(ScreenshotCommand.unneededResize(rect, width:1040,height:721, ready:true))
    }

    func testOnlyAnAlreadySettledTopAvoidsAScroll() {
        let page = FakePage()
        _ = page.evaluate("""
            var scrollX=0, scrollY=0, document = {readyState:'complete', fonts:{status:'loaded'},
                getAnimations:function(){return []}, images:[]};
            function scrollTo(){__count()}
            """)
        XCTAssertEqual(page.evaluate(ScreenshotCommand.scrollForCapture),"ready")
        XCTAssertEqual(page.executions,0)
        for change in ["scrollY=4", "scrollY=0; document.fonts.status='loading'",
                       "document.fonts.status='loaded'; document.images=[{complete:false}]",
                       "document.images=[];document.getAnimations=function(){return [{}]}",
                       "document.getAnimations=undefined"] {
            _ = page.evaluate(change)
            XCTAssertEqual(page.evaluate(ScreenshotCommand.scrollForCapture),"wait")
        }
        XCTAssertEqual(page.executions,5)
    }

    func testPNGAndDirectCropProduceSamePixels() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:dir, withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:dir) }
        let full = dir.appendingPathComponent("full.png")
        let direct = dir.appendingPathComponent("direct.png")
        let space = CGColorSpace(name:CGColorSpace.sRGB)!
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        func pixels(_ url:URL) throws -> Data {
            let src = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL,nil))
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(src,0,nil))
            let c = try XCTUnwrap(CGContext(data:nil,width:image.width,height:image.height,bitsPerComponent:8,
                bytesPerRow:image.width*4,space:space,bitmapInfo:info))
            c.draw(image,in:CGRect(x:0,y:0,width:image.width,height:image.height))
            return Data(bytes:c.data!,count:image.width*image.height*4)
        }
        let size = ProcessInfo.processInfo.environment["BENCHMARK_CROP"] == "1" ? 2048 : 256
        let c = try XCTUnwrap(CGContext(data:nil,width:size,height:size,bitsPerComponent:8,bytesPerRow:size*4,
                                      space:space,bitmapInfo:info))
        for i in 0..<size {
            c.setFillColor(red:CGFloat(i%255)/255,green:0.3,blue:0.8,alpha:CGFloat(i%127)/127)
            c.fill(CGRect(x:0,y:i,width:size,height:1))
        }
        let image = try XCTUnwrap(c.makeImage())
        let rect = CGRect(x:5,y:17,width:80,height:71)
        for scale:CGFloat in [1,1.5,2] {
            let width = Double(size)/Double(scale)
            let start = ProcessInfo.processInfo.systemUptime
            let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(full as CFURL,UTType.png.identifier as CFString,1,nil))
            CGImageDestinationAddImage(dest,image,nil)
            XCTAssertTrue(CGImageDestinationFinalize(dest))
            try ImageCropping.cropPNG(at:full.path,rectPoints:rect,windowWidthPoints:width)
            let mid = ProcessInfo.processInfo.systemUptime
            try ImageCropping.writeCrop(image,to:direct,rectPoints:rect,windowWidthPoints:width)
            let end = ProcessInfo.processInfo.systemUptime
            if size > 256 { print("crop",scale,mid-start,end-mid) }
            XCTAssertEqual(try pixels(full),try pixels(direct))
        }
    }
}
