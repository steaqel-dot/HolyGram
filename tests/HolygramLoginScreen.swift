import Foundation
import Vision

// Only simulator captures from a brand-new installation are examined here.
// Never print screen contents, which may include on-device notifications.
let request = VNRecognizeTextRequest()
// Some hosted VMs have no usable GPU for Vision.
request.recognitionLevel = .fast
request.usesCPUOnly = true
request.usesLanguageCorrection = false
request.recognitionLanguages = ["en-US"]
let url = URL(fileURLWithPath: CommandLine.arguments[1])
do {
    try VNImageRequestHandler(url: url, options: [:]).perform([request])
} catch {
    // No positive finding: the controller will capture and label the frames
    // for direct review. Do not print any recognized strings.
    print("manual")
    exit(0)
}
let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
let text = lines.joined(separator: " ").lowercased()
let compact = text.filter { $0.isLetter }
if let range = text.range(of: #"hg-(kc-[a-z]+|key-file|root|id|api|storage|passcode|ext|disk|group)"#, options: .regularExpression) {
    print(String(text[range]).uppercased())
} else if compact.contains("startmessaging") {
    print("welcome")
} else if compact.contains("phonenumber") && (compact.contains("country") || compact.contains("yourphone")) {
    print("login")
} else {
    print("pending")
}
