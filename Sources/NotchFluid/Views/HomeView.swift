import SwiftUI

struct HomeView: View {
    var body: some View {
        HStack(spacing: 12) {
            NotesWidget().frame(width: 330).widgetCard(glow: true).staggerIn(0)
            MirrorWidget().frame(width: 150).widgetCard(glow: true).staggerIn(1)
            TimerWidget().widgetCard(glow: true).staggerIn(2)
        }
    }
}
