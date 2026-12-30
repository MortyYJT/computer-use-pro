// Read one caller-supplied, cropped PNG. No screen-recording or AX permission.
// stdout is a private pipe back to the host. Do not log recognized content.
import Foundation
import ImageIO
import Vision

struct Observation: Encodable {
    let text: String
    let confidence: Float
    let x, y, width, height: Double
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

let input = FileHandle.standardInput.readDataToEndOfFile()
guard input.count < 16_000_000,
      let source = CGImageSourceCreateWithData(input as CFData, nil),
      CGImageSourceGetCount(source) == 1,
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
      image.width <= 8192, image.height <= 8192 else { fail("Invalid preview") }
let request = VNRecognizeTextRequest()
request.recognitionLanguages = ["zh-Hans", "en-US"]
request.recognitionLevel = .accurate
request.usesLanguageCorrection = false
do {
    try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
    let results = (request.results ?? []).compactMap { region -> Observation? in
        guard let item = region.topCandidates(1).first else { return nil }
        let box = region.boundingBox
        return Observation(text: item.string, confidence: item.confidence,
                           x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
    }
    FileHandle.standardOutput.write(try JSONEncoder().encode(results))
} catch {
    fail("Vision failed")
}
