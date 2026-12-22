import SwiftUI

struct MirrorWidget: View {
    @ObservedObject var cam = CameraController.shared

    var body: some View {
        VStack(spacing: 6) {
            Button { Haptics.tap(); cam.toggle() } label: {
                ZStack {
                    if cam.running {
                        CameraPreview(session: cam.session)
                            .clipShape(Circle())
                            .transition(.scale(scale: 0.3).combined(with: .opacity))
                    } else {
                        VStack(spacing: 6) {
                            Image(systemName: "web.camera").font(.system(size: 28, weight: .regular))
                            Text(L("Espelho")).font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(.white.opacity(0.85))
                        .transition(.opacity)
                    }
                }
                .frame(width: 124, height: 124)
                .bubble(Circle())
                .contentShape(Circle())
            }
            .buttonStyle(PressScaleStyle(scale: 0.95))
            if cam.denied {
                Text(L("Permita a câmera em Ajustes do Sistema"))
                    .font(.system(size: 9)).multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.6)).padding(.horizontal, 6)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
