import SwiftUI
import PhotosUI
import Vision
import UIKit

@main struct CardCaptureApp: App {
    var body: some Scene { WindowGroup { CaptureView() } }
}
struct CaptureView: View {
    @State private var picker: PhotosPickerItem?
    @State private var photo: UIImage?
    @State private var recognized = ""
    @State private var status = "Choose a photograph"
    @State private var camera = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Button("Take photograph") { camera = true }
                        .disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))
                    PhotosPicker("Import photograph", selection: $picker, matching: .images)
                    if let photo { Image(uiImage: photo).resizable().scaledToFit() }
                    Text(status)
                    Text(recognized).textSelection(.enabled)
                }.padding()
            }.navigationTitle("Card Capture")
        }.sheet(isPresented: $camera) {
            CameraView { image, data in
                camera = false
                process(image, data: data)
            }
        }.onChange(of: picker) { _, item in
            Task {
                do {
                    guard let data = try await item?.loadTransferable(type: Data.self), let image = UIImage(data: data) else { return }
                    process(image, data: data)
                } catch { status = error.localizedDescription }
            }
        }
    }
    func process(_ image: UIImage, data: Data) {
        do {
            let dir = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true).appendingPathComponent("Originals")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try data.write(to: dir.appendingPathComponent(UUID().uuidString + ".image"), options: .atomic)
            photo = image
            status = "Saved original · Recognizing text"
            recognized = ""
            guard let cg = image.cgImage else { return }
            let orientation = CGImagePropertyOrientation(image.imageOrientation)
            Task {
                do {
                    let result = try await Task.detached(priority: .utility) {
                        let request = VNRecognizeTextRequest()
                        request.recognitionLevel = .accurate
                        try VNImageRequestHandler(cgImage: cg, orientation: orientation).perform([request])
                        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
                    }.value
                    recognized = result
                    status = "OCR complete · Manual verification required"
                } catch { status = error.localizedDescription }
            }
        } catch { status = "Save failed: " + error.localizedDescription }
    }
}
extension CGImagePropertyOrientation {
    init(_ o: UIImage.Orientation) {
        switch o {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
struct CameraView: UIViewControllerRepresentable {
    var done: (UIImage, Data) -> Void
    @Environment(\.dismiss) var dismiss
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController()
        p.sourceType = .camera
        p.delegate = context.coordinator
        return p
    }
    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}
    class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraView
        init(_ parent: CameraView) { self.parent = parent }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            guard let image = info[.originalImage] as? UIImage else { parent.dismiss(); return }
            if let url = info[.imageURL] as? URL, let data = try? Data(contentsOf: url) { parent.done(image, data) }
            else if let data = image.pngData() { parent.done(image, data) }
            else { parent.dismiss() }
        }
    }
}
