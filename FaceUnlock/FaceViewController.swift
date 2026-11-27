import UIKit
import AVFoundation
import Vision

final class FaceViewController: UIViewController, AVCaptureVideoDataOutputSampleBufferDelegate {
    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "faceunlock.camera")
    private let visionQueue = DispatchQueue(label: "faceunlock.vision")
    private let statusLabel = UILabel()
    private let preview = UIView()
    private let enrollButton = UIButton(type: .system)
    private let recognizeButton = UIButton(type: .system)
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var isEnrolling = false
    private var isRecognizing = false
    private var lastAnalysis = Date.distantPast
    private var enrollmentSamples: [VNFeaturePrintObservation] = []
    private let templateURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("face-template.data")

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        buildUI()
        requestCamera()
    }

    private func buildUI() {
        let title = UILabel()
        title.text = "FaceUnlock"
        title.font = .systemFont(ofSize: 30, weight: .bold)
        title.textAlignment = .center

        statusLabel.text = "Allow camera access to begin."
        statusLabel.font = .systemFont(ofSize: 16, weight: .medium)
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0

        preview.backgroundColor = .black
        preview.layer.cornerRadius = 18
        preview.clipsToBounds = true

        style(enrollButton, title: "Enroll my face", action: #selector(enroll))
        style(recognizeButton, title: "Recognize me", action: #selector(recognize))
        recognizeButton.isEnabled = FileManager.default.fileExists(atPath: templateURL.path)

        let note = UILabel()
        note.text = "Demo only — this does not unlock iOS or replace your passcode / Touch ID. Face data stays on this device."
        note.font = .systemFont(ofSize: 12)
        note.textColor = .secondaryLabel
        note.textAlignment = .center
        note.numberOfLines = 0

        let stack = UIStackView(arrangedSubviews: [title, preview, statusLabel, enrollButton, recognizeButton, note])
        stack.axis = .vertical
        stack.spacing = 18
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -20),
            stack.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor),
            preview.heightAnchor.constraint(equalTo: stack.widthAnchor, multiplier: 0.85),
            enrollButton.heightAnchor.constraint(equalToConstant: 48),
            recognizeButton.heightAnchor.constraint(equalToConstant: 48)
        ])
    }

    private func style(_ button: UIButton, title: String, action: Selector) {
        button.setTitle(title, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        button.backgroundColor = .systemBlue
        button.tintColor = .white
        button.layer.cornerRadius = 12
        button.addTarget(self, action: action, for: .touchUpInside)
    }

    private func requestCamera() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: configureCamera()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted { self?.configureCamera() }
                    else { self?.statusLabel.text = "Camera permission is required." }
                }
            }
        default:
            statusLabel.text = "Enable camera access in Settings to use the demo."
        }
    }

    private func configureCamera() {
        sessionQueue.async {
            self.session.beginConfiguration()
            self.session.sessionPreset = .medium
            guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front),
                  let input = try? AVCaptureDeviceInput(device: camera),
                  self.session.canAddInput(input) else {
                self.session.commitConfiguration()
                DispatchQueue.main.async { self.statusLabel.text = "Front camera is unavailable." }
                return
            }
            self.session.addInput(input)
            let output = AVCaptureVideoDataOutput()
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(self, queue: self.visionQueue)
            guard self.session.canAddOutput(output) else {
                self.session.commitConfiguration()
                DispatchQueue.main.async { self.statusLabel.text = "Could not configure camera output." }
                return
            }
            self.session.addOutput(output)
            self.session.commitConfiguration()
            DispatchQueue.main.async {
                let layer = AVCaptureVideoPreviewLayer(session: self.session)
                layer.videoGravity = .resizeAspectFill
                layer.frame = self.preview.bounds
                self.preview.layer.addSublayer(layer)
                self.previewLayer = layer
                self.view.setNeedsLayout()
                self.statusLabel.text = "Camera ready. Enroll your face first."
            }
            self.session.startRunning()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = preview.bounds
    }

    @objc private func enroll() {
        enrollmentSamples.removeAll()
        isEnrolling = true
        isRecognizing = false
        statusLabel.text = "Look straight at the camera and hold still… (1/3)"
    }

    @objc private func recognize() {
        guard FileManager.default.fileExists(atPath: templateURL.path) else {
            statusLabel.text = "Enroll your face first."
            return
        }
        isRecognizing = true
        isEnrolling = false
        statusLabel.text = "Looking for your face…"
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard isEnrolling || isRecognizing, Date().timeIntervalSince(lastAnalysis) > 1.0,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastAnalysis = Date()
        let orientations: [CGImagePropertyOrientation] = [.leftMirrored, .rightMirrored, .up, .down, .left, .right]
        var detectedFace: VNFaceObservation?
        var detectedOrientation: CGImagePropertyOrientation = .leftMirrored
        do {
            for orientation in orientations {
                let request = VNDetectFaceRectanglesRequest()
                try VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: orientation).perform([request])
                if let face = request.results?.first {
                    detectedFace = face
                    detectedOrientation = orientation
                    break
                }
            }
            guard let face = detectedFace else {
                DispatchQueue.main.async { self.statusLabel.text = "No face detected. Center your full face in the frame and improve lighting." }
                return
            }
            let featureRequest = VNGenerateImageFeaturePrintRequest()
            featureRequest.regionOfInterest = face.boundingBox
            try VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: detectedOrientation).perform([featureRequest])
            guard let observation = featureRequest.results?.first else { return }

            if isEnrolling {
                enrollmentSamples.append(observation)
                let sampleCount = enrollmentSamples.count
                if sampleCount < 3 {
                    DispatchQueue.main.async {
                        self.statusLabel.text = "Keep your face steady… (\(sampleCount + 1)/3)"
                    }
                    return
                }
                let data = try NSKeyedArchiver.archivedData(withRootObject: enrollmentSamples, requiringSecureCoding: false)
                try FileManager.default.createDirectory(at: templateURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: templateURL, options: .atomic)
                enrollmentSamples.removeAll()
                isEnrolling = false
                DispatchQueue.main.async {
                    self.recognizeButton.isEnabled = true
                    self.statusLabel.text = "Face enrolled on this device. Tap Recognize me to test."
                }
            } else if isRecognizing {
                let data = try Data(contentsOf: templateURL)
                let decoded = try NSKeyedUnarchiver.unarchiveTopLevelObjectWithData(data)
                let savedSamples: [VNFeaturePrintObservation]
                if let samples = decoded as? [VNFeaturePrintObservation] {
                    savedSamples = samples
                } else if let single = decoded as? VNFeaturePrintObservation {
                    savedSamples = [single]
                } else {
                    DispatchQueue.main.async { self.statusLabel.text = "Saved face data could not be read. Enroll again." }
                    return
                }
                var bestDistance = Float.greatestFiniteMagnitude
                for saved in savedSamples {
                    var distance: Float = 0
                    try observation.computeDistance(&distance, to: saved)
                    bestDistance = min(bestDistance, distance)
                }
                if bestDistance < 1.0 {
                    isRecognizing = false
                    DispatchQueue.main.async {
                        self.statusLabel.text = "Face recognized ✓\nDemo complete. Swipe up manually if you wish; iOS lock remains unchanged."
                    }
                } else {
                    DispatchQueue.main.async { self.statusLabel.text = "Not matched. Distance: \\(String(format: "%.3f", bestDistance)) / limit 1.000. Saved samples: \\(savedSamples.count). Keep your face centered and try again." }
                }
            }
        } catch {
            DispatchQueue.main.async { self.statusLabel.text = "Recognition error: \\(error.localizedDescription)" }
        }
    }
}