import AppKit

/// O app não aparece no Dock nem tem barra de menus, mas é pelo menu Editar que o macOS entrega ⌘C, ⌘V, ⌘X, ⌘A e ⌘Z aos campos de texto.
enum EditMenu {
    static func install() {
        let edit = NSMenu(title: L("Editar"))
        edit.addItem(withTitle: L("Desfazer"), action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: L("Refazer"), action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: L("Recortar"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: L("Copiar"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: L("Colar"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: L("Selecionar Tudo"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let main = NSMenu()
        main.addItem(NSMenuItem())                      // o primeiro é sempre o menu do app
        let item = NSMenuItem(title: L("Editar"), action: nil, keyEquivalent: "")
        item.submenu = edit
        main.addItem(item)
        NSApp.mainMenu = main
    }
}
