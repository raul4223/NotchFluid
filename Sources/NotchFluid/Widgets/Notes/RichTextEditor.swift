import SwiftUI
import AppKit

/// Controla o NSTextView (formatação, troca de páginas).
final class NotesController: ObservableObject {
    static let shared = NotesController()
    static let palette: [NSColor] = [
        .white, NSColor(red: 0.35, green: 0.65, blue: 1, alpha: 1), NSColor(red: 1, green: 0.45, blue: 0.8, alpha: 1),
        NSColor(red: 1, green: 0.85, blue: 0.3, alpha: 1), NSColor(red: 0.4, green: 0.9, blue: 0.5, alpha: 1)
    ]
    static let pageColors: [Color] = [
        Color(red: 1, green: 0.85, blue: 0.3), Color(red: 0.35, green: 0.65, blue: 1), Color(red: 1, green: 0.45, blue: 0.8)
    ]

    @Published var isEmpty = true
    @Published private(set) var page = 0
    private var colorIndex = 0
    weak var textView: NSTextView?
    private let store = NotesStore.shared

    func attach(_ tv: NSTextView) {
        textView = tv
        tv.typingAttributes = NotesStore.defaultAttributes
        tv.textStorage?.setAttributedString(store.load(page))
        isEmpty = tv.string.isEmpty
    }

    func switchPage(_ n: Int) {
        guard n != page, let tv = textView else { page = n; return }
        store.saveNow(page, tv.attributedString())
        page = n
        tv.textStorage?.setAttributedString(store.load(n))
        tv.typingAttributes = NotesStore.defaultAttributes
        isEmpty = tv.string.isEmpty
    }

    func textChanged() {
        guard let tv = textView else { return }
        isEmpty = tv.string.isEmpty
        store.schedule(page, tv.attributedString())
    }

    func flush() {
        guard let tv = textView else { return }
        store.saveNow(page, tv.attributedString())
    }

    // MARK: Formatação
    func toggleTrait(_ trait: NSFontTraitMask) {
        guard let tv = textView, let ts = tv.textStorage else { return }
        let fm = NSFontManager.shared
        let range = tv.selectedRange()
        func toggled(_ f: NSFont) -> NSFont {
            fm.traits(of: f).contains(trait) ? fm.convert(f, toNotHaveTrait: trait) : fm.convert(f, toHaveTrait: trait)
        }
        if range.length > 0 {
            ts.beginEditing()
            ts.enumerateAttribute(.font, in: range) { v, r, _ in
                ts.addAttribute(.font, value: toggled((v as? NSFont) ?? NotesStore.defaultFont), range: r)
            }
            ts.endEditing()
            tv.didChangeText()
        } else {
            var ta = tv.typingAttributes
            ta[.font] = toggled((ta[.font] as? NSFont) ?? NotesStore.defaultFont)
            tv.typingAttributes = ta
        }
    }

    func toggleUnderline() {
        guard let tv = textView, let ts = tv.textStorage else { return }
        let range = tv.selectedRange()
        if range.length > 0 {
            let cur = ts.attribute(.underlineStyle, at: range.location, effectiveRange: nil) as? Int ?? 0
            if cur == 0 { ts.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: range) }
            else { ts.removeAttribute(.underlineStyle, range: range) }
            tv.didChangeText()
        } else {
            var ta = tv.typingAttributes
            let cur = ta[.underlineStyle] as? Int ?? 0
            ta[.underlineStyle] = cur == 0 ? NSUnderlineStyle.single.rawValue : 0
            tv.typingAttributes = ta
        }
    }

    func cycleColor() {
        guard let tv = textView, let ts = tv.textStorage else { return }
        colorIndex = (colorIndex + 1) % Self.palette.count
        let c = Self.palette[colorIndex]
        let range = tv.selectedRange()
        if range.length > 0 { ts.addAttribute(.foregroundColor, value: c, range: range); tv.didChangeText() }
        var ta = tv.typingAttributes
        ta[.foregroundColor] = c
        tv.typingAttributes = ta
    }
}

struct RichTextEditor: NSViewRepresentable {
    let controller: NotesController
    var onFocus: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(controller: controller, onFocus: onFocus) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        let tv = scroll.documentView as! NSTextView
        tv.drawsBackground = false
        tv.textColor = .white
        tv.font = NotesStore.defaultFont
        tv.isRichText = true
        tv.allowsUndo = true
        tv.insertionPointColor = NSColor(red: 0.35, green: 0.65, blue: 1, alpha: 1)
        tv.textContainerInset = NSSize(width: 4, height: 6)
        tv.delegate = context.coordinator
        controller.attach(tv)
        return scroll
    }
    func updateNSView(_ nsView: NSScrollView, context: Context) { context.coordinator.onFocus = onFocus }

    final class Coordinator: NSObject, NSTextViewDelegate {
        let controller: NotesController
        var onFocus: (Bool) -> Void
        init(controller: NotesController, onFocus: @escaping (Bool) -> Void) { self.controller = controller; self.onFocus = onFocus }
        func textDidChange(_ notification: Notification) { controller.textChanged() }
        func textDidBeginEditing(_ notification: Notification) { onFocus(true) }
        func textDidEndEditing(_ notification: Notification) { onFocus(false); controller.flush() }
    }
}
