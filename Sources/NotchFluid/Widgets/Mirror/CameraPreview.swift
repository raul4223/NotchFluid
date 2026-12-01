import SwiftUI
import AVFoundation

final class CameraController: ObservableObject {
    static let shared = CameraController()
    let session = AVCaptureSession()
    @Published var running = false
    @Published var denied = false

    init() {
        NotificationCenter.default.addObserver(forName: .notchDidClose, object: nil, queue: .main) { [weak self] _ in
            self?.stop()
        }
    }

    /// Toda operação da sessão (configurar, ligar, desligar) passa por ESTA fila serial.
    /// Antes, start/stop rodavam em filas globais diferentes e podiam se cruzar → crash
    /// (NSGenericException "collection mutated while being enumerated" dentro de startRunning).
    private let sessionQueue = DispatchQueue(label: "nf.camera.session")
    private var wantsRunning = false          // intenção atual (lida/escrita só na main)

    func toggle() { wantsRunning ? stop() : start() }

    func start() {
        guard !wantsRunning else { return }
        wantsRunning = true
        AVCaptureDevice.requestAccess(for: .video) { ok in
            DispatchQueue.main.async {
                guard ok else { self.denied = true; self.wantsRunning = false; return }
                guard self.wantsRunning else { return }        // usuário já desligou / notch fechou
                withAnimation(Anim.open) { self.running = true }
                self.sessionQueue.async {
                    let s = self.session
                    if s.inputs.isEmpty,
                       let dev = AVCaptureDevice.default(for: .video),
                       let input = try? AVCaptureDeviceInput(device: dev) {
                        s.beginConfiguration()
                        if s.canSetSessionPreset(.medium) { s.sessionPreset = .medium }
                        if s.canAddInput(input) { s.addInput(input) }
                        s.commitConfiguration()
                    }
                    if !s.isRunning { s.startRunning() }
                    // se pediram para parar enquanto ligava, desliga em seguida (mesma fila → sem corrida)
                    DispatchQueue.main.async {
                        if !self.wantsRunning { self.sessionQueue.async { if s.isRunning { s.stopRunning() } } }
                    }
                }
            }
        }
    }

    func stop() {
        guard wantsRunning || running else { return }
        wantsRunning = false
        withAnimation(Anim.close) { running = false }
        sessionQueue.async { [session] in if session.isRunning { session.stopRunning() } }
    }
}

struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        v.wantsLayer = true
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.connection?.automaticallyAdjustsVideoMirroring = false
        layer.connection?.isVideoMirrored = true
        v.layer = layer
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) {
        if let l = nsView.layer as? AVCaptureVideoPreviewLayer, let c = l.connection {
            c.automaticallyAdjustsVideoMirroring = false
            c.isVideoMirrored = true
        }
    }
}
