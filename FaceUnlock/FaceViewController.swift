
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
    private var enrollmentSamples: [[Double]] = []
    private var lockScreenView: UIView?
    private var enrollmentFrameCount = 0

    private var successEngine: AVAudioEngine?
    private var successSource: AVAudioSourceNode?

    private let templateURL = FileManager.default.urls(
        for: .applicationSupportDirectory,
        in: .userDomainMask
    )[0].appendingPathComponent("face-template.data")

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

        recognizeButton.isEnabled = FileManager.default.fileExists(
            atPath: templateURL.path
        )

        let note = UILabel()
        note.text = "Demo only — this does not unlock iOS or replace your passcode / Touch ID. Face data stays on this device."
        note.font = .systemFont(ofSize: 12)
        note.textColor = .secondaryLabel
        note.textAlignment = .center
        note.numberOfLines = 0

        let stack = UIStackView(
            arrangedSubviews: [
                title, preview, statusLabel,
                enrollButton, recognizeButton, note
            ]
        )

        stack.axis = .vertical
        stack.spacing = 18
        stack.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.leadingAnchor,
                constant: 20
            ),
            stack.trailingAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.trailingAnchor,
                constant: -20
            ),
            stack.centerYAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.centerYAnchor
            ),
            preview.heightAnchor.constraint(
                equalTo: stack.widthAnchor,
                multiplier: 0.85
            ),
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
        case .authorized:
            configureCamera()

        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted {
                        self?.configureCamera()
                    } else {
                        self?.statusLabel.text = "Camera permission is required."
                    }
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

            guard let camera = AVCaptureDevice.default(
                .builtInWideAngleCamera,
                for: .video,
                position: .front
            ),
            let input = try? AVCaptureDeviceInput(device: camera),
            self.session.canAddInput(input) else {
                self.session.commitConfiguration()
                DispatchQueue.main.async {
                    self.statusLabel.text = "Front camera is unavailable."
                }
                return
            }

            self.session.addInput(input)

            let output = AVCaptureVideoDataOutput()
            output.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String:
                    kCVPixelFormatType_32BGRA
            ]
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(self, queue: self.visionQueue)

            guard self.session.canAddOutput(output) else {
                self.session.commitConfiguration()
                DispatchQueue.main.async {
                    self.statusLabel.text = "Could not configure camera output."
                }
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
        enrollmentFrameCount = 0
        lastAnalysis = .distantPast
        isEnrolling = true
        isRecognizing = false
        statusLabel.text = "Look straight at the camera and hold still… (1/5)"
    }

    @objc private func recognize() {
        guard FileManager.default.fileExists(atPath: templateURL.path) else {
            statusLabel.text = "Enroll your face first."
            return
        }

        lastAnalysis = .distantPast
        isRecognizing = true
        isEnrolling = false
        statusLabel.text = "Looking for your face…"
    }

    private func center(of region: VNFaceLandmarkRegion2D?) -> CGPoint? {
        guard let points = region?.normalizedPoints, !points.isEmpty else {
            return nil
        }

        let sum = points.reduce(CGPoint.zero) { partial, point in
            CGPoint(
                x: partial.x + CGFloat(point.x),
                y: partial.y + CGFloat(point.y)
            )
        }

        return CGPoint(
            x: sum.x / CGFloat(points.count),
            y: sum.y / CGFloat(points.count)
        )
    }

    private func makeLandmarkTemplate(from face: VNFaceObservation) -> [Double]? {
        guard let landmarks = face.landmarks,
              let leftEye = center(of: landmarks.leftEye),
              let rightEye = center(of: landmarks.rightEye),
              let nose = center(of: landmarks.nose),
              let lips = center(of: landmarks.outerLips) else {
            return nil
        }

        let dx = rightEye.x - leftEye.x
        let dy = rightEye.y - leftEye.y
        let eyeDistance = hypot(dx, dy)

        guard eyeDistance > 0.01 else {
            return nil
        }

        let ux = dx / eyeDistance
        let uy = dy / eyeDistance
        let vx = -uy
        let vy = ux

        func normalized(_ point: CGPoint) -> [Double] {
            let px = point.x - leftEye.x
            let py = point.y - leftEye.y

            return [
                Double((px * ux + py * uy) / eyeDistance),
                Double((px * vx + py * vy) / eyeDistance)
            ]
        }

        return normalized(nose) + normalized(lips)
    }

    // MARK: - Soft Success Sound

    private func playSuccessEffects() {
        let feedback = UINotificationFeedbackGenerator()
        feedback.prepare()
        feedback.notificationOccurred(.success)

        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(
                .playback,
                mode: .default,
                options: [.mixWithOthers]
            )
            try audioSession.setActive(true)

            let engine = AVAudioEngine()
            let sampleRate = 44100.0

            let format = AVAudioFormat(
                standardFormatWithSampleRate: sampleRate,
                channels: 1
            )!

            let state = SuccessToneState(sampleRate: sampleRate)

            let source = AVAudioSourceNode {
                _, _, frameCount, audioBufferList -> OSStatus in

                let buffers = UnsafeMutableAudioBufferListPointer(
                    audioBufferList
                )

                for buffer in buffers {
                    guard let data = buffer.mData?.assumingMemoryBound(
                        to: Float.self
                    ) else {
                        continue
                    }

                    for i in 0..<Int(frameCount) {
                        data[i] = state.nextSample()
                    }
                }

                return noErr
            }

            engine.attach(source)
            engine.connect(
                source,
                to: engine.mainMixerNode,
                format: format
            )

            try engine.start()

            successSource = source
            successEngine = engine

            DispatchQueue.main.asyncAfter(
                deadline: .now() + 0.85
            ) { [weak self] in
                self?.successEngine?.stop()
                self?.successEngine = nil
                self?.successSource = nil
            }

        } catch {
            statusLabel.text =
                "Could not play success sound: \(error.localizedDescription)"
        }
    }

    // MARK: - Demo Lock Screen

    private func showDemoLockScreen() {
        guard lockScreenView == nil else {
            return
        }

        previewLayer?.isHidden = true
        preview.isHidden = true

        let overlay = UIView()
        overlay.translatesAutoresizingMaskIntoConstraints = false
        overlay.backgroundColor = UIColor(
            red: 0.035,
            green: 0.055,
            blue: 0.10,
            alpha: 1
        )
        overlay.isOpaque = true
        overlay.alpha = 0

        view.addSubview(overlay)

        NSLayoutConstraint.activate([
            overlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            overlay.topAnchor.constraint(equalTo: view.topAnchor),
            overlay.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        view.layoutIfNeeded()
        view.bringSubviewToFront(overlay)

        let dateLabel = UILabel()
        dateLabel.text = DateFormatter.localizedString(
            from: Date(),
            dateStyle: .full,
            timeStyle: .none
        )
        dateLabel.textColor = UIColor.white.withAlphaComponent(0.85)
        dateLabel.font = .systemFont(ofSize: 18, weight: .medium)
        dateLabel.textAlignment = .center

        let timeLabel = UILabel()
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        timeLabel.text = formatter.string(from: Date())
        timeLabel.textColor = .white
        timeLabel.font = .systemFont(ofSize: 76, weight: .thin)
        timeLabel.textAlignment = .center

        let matchedLabel = UILabel()
        matchedLabel.text = "Face recognized ✓"
        matchedLabel.textColor = UIColor(
            red: 0.40,
            green: 0.92,
            blue: 0.66,
            alpha: 1
        )
        matchedLabel.font = .systemFont(ofSize: 19, weight: .semibold)
        matchedLabel.textAlignment = .center

        matchedLabel.layer.shadowColor = UIColor.systemGreen.cgColor
        matchedLabel.layer.shadowRadius = 14
        matchedLabel.layer.shadowOpacity = 0.8
        matchedLabel.layer.shadowOffset = .zero
        matchedLabel.transform = CGAffineTransform(scaleX: 0.85, y: 0.85)

        let instructionLabel = UILabel()
        instructionLabel.text = "Swipe up to open"
        instructionLabel.textColor = .white
        instructionLabel.font = .systemFont(ofSize: 16, weight: .medium)
        instructionLabel.textAlignment = .center
        instructionLabel.translatesAutoresizingMaskIntoConstraints = false

        let indicator = UIView()
        indicator.backgroundColor = .white
        indicator.layer.cornerRadius = 2.5
        indicator.translatesAutoresizingMaskIntoConstraints = false

        let stack = UIStackView(
            arrangedSubviews: [dateLabel, timeLabel, matchedLabel]
        )
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false

        overlay.addSubview(stack)
        overlay.addSubview(instructionLabel)
        overlay.addSubview(indicator)

        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
            stack.centerYAnchor.constraint(
                equalTo: overlay.centerYAnchor,
                constant: -35
            ),
            stack.leadingAnchor.constraint(
                equalTo: overlay.leadingAnchor,
                constant: 24
            ),
            stack.trailingAnchor.constraint(
                equalTo: overlay.trailingAnchor,
                constant: -24
            ),
            instructionLabel.centerXAnchor.constraint(
                equalTo: overlay.centerXAnchor
            ),
            instructionLabel.bottomAnchor.constraint(
                equalTo: indicator.topAnchor,
                constant: -18
            ),
            indicator.centerXAnchor.constraint(
                equalTo: overlay.centerXAnchor
            ),
            indicator.bottomAnchor.constraint(
                equalTo: overlay.safeAreaLayoutGuide.bottomAnchor,
                constant: -12
            ),
            indicator.widthAnchor.constraint(equalToConstant: 135),
            indicator.heightAnchor.constraint(equalToConstant: 5)
        ])

        let swipe = UIPanGestureRecognizer(
            target: self,
            action: #selector(handleLockSwipe(_:))
        )
        overlay.addGestureRecognizer(swipe)

        lockScreenView = overlay

        playSuccessEffects()

        UIView.animate(
            withDuration: 0.35,
            animations: {
                overlay.alpha = 1
                matchedLabel.transform = CGAffineTransform(
                    scaleX: 1.08,
                    y: 1.08
                )
            },
            completion: { _ in
                UIView.animate(withDuration: 0.20) {
                    matchedLabel.transform = .identity
                }
            }
        )
    }

    @objc private func handleLockSwipe(_ gesture: UIPanGestureRecognizer) {
        guard let overlay = lockScreenView else {
            return
        }

        let translation = gesture.translation(in: overlay)

        if gesture.state == .changed, translation.y < 0 {
            overlay.transform = CGAffineTransform(
                translationX: 0,
                y: max(translation.y, -view.bounds.height)
            )

        } else if gesture.state == .ended {
            let velocity = gesture.velocity(in: overlay).y

            if translation.y < -90 || velocity < -500 {
                UIView.animate(
                    withDuration: 0.28,
                    animations: {
                        overlay.transform = CGAffineTransform(
                            translationX: 0,
                            y: -self.view.bounds.height
                        )
                        overlay.alpha = 0
                    },
                    completion: { _ in
                        overlay.removeFromSuperview()
                        self.lockScreenView = nil
                        self.preview.isHidden = false
                        self.previewLayer?.isHidden = false

                        self.statusLabel.text =
                            "Demo unlocked ✓\niOS lock screen remains unchanged."
                    }
                )
            } else {
                UIView.animate(withDuration: 0.22) {
                    overlay.transform = .identity
                }
            }
        }
    }

    // MARK: - Face Recognition

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard isEnrolling || isRecognizing,
              Date().timeIntervalSince(lastAnalysis) > 1.0,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer)
        else {
            return
        }

        lastAnalysis = Date()

        let orientations: [CGImagePropertyOrientation] = [
            .leftMirrored, .rightMirrored, .up,
            .down, .left, .right
        ]

        var currentTemplates: [[Double]] = []

        do {
            for orientation in orientations {
                let handler = VNImageRequestHandler(
                    cvPixelBuffer: pixelBuffer,
                    orientation: orientation
                )

                let request = VNDetectFaceLandmarksRequest()
                try handler.perform([request])

                guard let face = request.results?.first,
                      let template = makeLandmarkTemplate(from: face)
                else {
                    continue
                }

                currentTemplates.append(template)
                break
            }

            guard let current = currentTemplates.first else {
                DispatchQueue.main.async {
                    self.statusLabel.text =
                        "No usable face landmarks. Center your full face and improve lighting."
                }
                return
            }

            if isEnrolling {
                enrollmentSamples.append(current)
                enrollmentFrameCount += 1

                let frameCount = enrollmentFrameCount

                if frameCount < 5 {
                    DispatchQueue.main.async {
                        self.statusLabel.text =
                            "Hold still while landmarks are captured… (\(frameCount + 1)/5)"
                    }
                    return
                }

                let data = try JSONEncoder().encode(enrollmentSamples)

                try FileManager.default.createDirectory(
                    at: templateURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )

                try data.write(to: templateURL, options: .atomic)

                let savedCount = enrollmentSamples.count
                enrollmentSamples.removeAll()
                enrollmentFrameCount = 0
                isEnrolling = false

                DispatchQueue.main.async {
                    self.recognizeButton.isEnabled = true
                    self.statusLabel.text =
                        "Face landmarks enrolled (\(savedCount) samples). Tap Recognize me to test."
                }

            } else if isRecognizing {
                let data = try Data(contentsOf: templateURL)

                let savedSamples = try JSONDecoder().decode(
                    [[Double]].self,
                    from: data
                )

                guard let first = savedSamples.first,
                      first.count == current.count
                else {
                    DispatchQueue.main.async {
                        self.statusLabel.text =
                            "Saved template format is old or invalid. Enroll your face again."
                    }
                    return
                }

                var bestDistance = Double.greatestFiniteMagnitude

                for saved in savedSamples where saved.count == current.count {
                    let squared = zip(current, saved).reduce(0.0) {
                        partial, pair in
                        let delta = pair.0 - pair.1
                        return partial + delta * delta
                    }

                    bestDistance = min(
                        bestDistance,
                        sqrt(squared / Double(current.count))
                    )
                }

                let demoLimit = 0.12

                if bestDistance < demoLimit {
                    isRecognizing = false

                    DispatchQueue.main.async {
                        self.showDemoLockScreen()
                    }
                } else {
                    DispatchQueue.main.async {
                        self.statusLabel.text =
                            "Landmarks not matched. Distance: \(String(format: "%.4f", bestDistance)) / demo limit \(String(format: "%.2f", demoLimit)). Samples: \(savedSamples.count). Try again in steady, even lighting."
                    }
                }
            }

        } catch {
            DispatchQueue.main.async {
                self.statusLabel.text =
                    "Landmark recognition error: \(error.localizedDescription)"
            }
        }
    }
}

// MARK: - Soft Original Success Tone Generator

private final class SuccessToneState {

    private let sampleRate: Double
    private var frame: Int = 0

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
    }

    func nextSample() -> Float {

        let time = Double(frame) / sampleRate
        let duration = 0.72

        if time >= duration {
            frame += 1
            return 0
        }

        let frequencies: [(Double, Double)] = [
            (659.25, 0.0),
            (880.00, 0.12),
            (1174.66, 0.30)
        ]

        var sample = 0.0

        for (frequency, start) in frequencies {

            let localTime = time - start

            if localTime >= 0 && localTime < 0.42 {

                let attack = min(1.0, localTime / 0.025)

                let release = min(
                    1.0,
                    (0.42 - localTime) / 0.16
                )

                let envelope = attack * release

                sample += sin(
                    2.0 * Double.pi * frequency * localTime
                ) * 0.12 * envelope
            }
        }

        let fadeOut = min(
            1.0,
            max(0.0, (duration - time) / 0.12)
        )

        frame += 1

        return Float(sample * fadeOut)
    }
}
