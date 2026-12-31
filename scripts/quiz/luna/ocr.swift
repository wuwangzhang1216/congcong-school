import Foundation
import PDFKit
import Vision

let args = CommandLine.arguments
let doc = PDFDocument(url: URL(fileURLWithPath: args[1]))!
for i in (Int(args[2])!-1)..<min(doc.pageCount,Int(args[3])!) {
    try autoreleasepool {
        guard let page = doc.page(at:i) else {return}
        let image = page.thumbnail(of:NSSize(width:1450,height:1950),for:.mediaBox)
        let request = VNRecognizeTextRequest()
        request.recognitionLanguages = ["zh-Hans","en-US"]
        request.recognitionLevel = .accurate
        let handler = VNImageRequestHandler(cgImage:image.cgImage(forProposedRect:nil,context:nil,hints:nil)!)
        try handler.perform([request])
        let lines = (request.results ?? []).compactMap{$0.topCandidates(1).first?.string}
        print("## PDF page \(i+1)\n"+lines.joined(separator:"\n"))
        fflush(stdout)
    }
}
