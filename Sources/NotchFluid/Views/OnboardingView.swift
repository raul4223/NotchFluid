import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject var vm: NotchViewModel
    @LState private var blink = false
    @LState private var reveal: CGFloat = 0
    private let pink = Color(red: 1, green: 0.35, blue: 0.85)
    private let blinkTimer = Timer.publish(every: 3.5, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 8) {
            Spacer().frame(height: vm.notchSize.height + 6)
            face
            hello
            Text("Welcome to NotchFluid!").font(.title2.bold()).foregroundStyle(.white)
            Text("Uma nova maneira de interagir com o seu notch")
                .font(.system(size: 13)).foregroundStyle(.white.opacity(0.6))
            Spacer(minLength: 4)
            GlassCapsuleButton(tint: Color(red: 0.15, green: 0.4, blue: 1).opacity(0.9)) {
                Settings.didOnboard = true
                vm.isPinned = false
                withAnimation(Anim.open) { vm.tab = .home }
            } label: {
                Text("Get Started").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 28).padding(.vertical, 10)
            }
            .padding(.bottom, 30)
        }
        .frame(maxWidth: .infinity)
        .onAppear {
            reveal = 0
            withAnimation(.timingCurve(0.45, 0.05, 0.35, 1, duration: 2.6).delay(0.55)) { reveal = 1 }
        }
        .onReceive(blinkTimer) { _ in
            withAnimation(.easeOut(duration: 0.06)) { blink = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { withAnimation(.easeOut(duration: 0.08)) { blink = false } }
        }
    }

    var face: some View {
        HStack(alignment: .center, spacing: 14) {
            Capsule().fill(pink).frame(width: 4, height: 18).scaleEffect(y: blink ? 0.1 : 1)
            Capsule().fill(pink).frame(width: 4, height: 18).scaleEffect(y: blink ? 0.1 : 1)
            Capsule().fill(pink).frame(width: 14, height: 3).offset(y: 6)
            Text("?").font(.system(size: 10, weight: .bold)).foregroundStyle(pink).offset(y: -8)
        }
        .shadow(color: pink, radius: 6).shadow(color: pink, radius: 6)
        .frame(height: 30)
    }

    var hello: some View {
        // Traço único que "se escreve", como o hello do primeiro boot do Mac
        HelloShape()
            .trim(from: 0, to: reveal)
            .stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            .shadow(color: .white.opacity(0.35), radius: 6)
            .frame(width: 150, height: 64)
            .frame(height: 70)
    }
}
