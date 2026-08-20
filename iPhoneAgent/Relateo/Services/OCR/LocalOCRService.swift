import Vision
import CoreGraphics

/// 基于 Vision `VNRecognizeTextRequest` 的本地 OCR 实现。
struct LocalOCRService: OCRService {

    func recognizeText(from image: CGImage) async throws -> [RecognizedTextLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "en"]
        request.usesLanguageCorrection = true

        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            throw RelateoError.ocrFailed
        }

        guard let observations = request.results else { return [] }
        var lines: [RecognizedTextLine] = []
        for observation in observations {
            guard let candidate = observation.topCandidates(1).first else { continue }
            lines.append(RecognizedTextLine(
                text: candidate.string,
                boundingBox: observation.boundingBox,
                confidence: candidate.confidence
            ))
        }
        return lines
    }
}
