import AppKit
import UniformTypeIdentifiers

func loadFileURLs(from providers: [NSItemProvider], completion: @escaping ([URL]) -> Void) {
    let group = DispatchGroup()
    var urls: [URL] = []
    let lock = NSLock()
    for p in providers where p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
        group.enter()
        p.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            if let data = item as? Data, let u = URL(dataRepresentation: data, relativeTo: nil) {
                lock.lock(); urls.append(u); lock.unlock()
            }
            group.leave()
        }
    }
    group.notify(queue: .main) { completion(urls) }
}

func airDrop(_ urls: [URL]) {
    NSSharingService(named: .sendViaAirDrop)?.perform(withItems: urls)
}
