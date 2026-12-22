import Foundation

/// Texto no idioma do Mac. O código fala português; as traduções ficam em `Resources/<idioma>.lproj/Localizable.strings`,
/// com a frase em português como chave e `%@` no lugar de cada `\(…)`. Idioma sem tradução cai no inglês.
/// `scripts/check-strings.py` confere se toda frase marcada com `L` tem tradução.
func L(_ k: LocalizedKey) -> String {
    let parts = Bundle.main.localizedString(forKey: k.key, value: k.key, table: nil).components(separatedBy: "%@")
    guard parts.count > 1 else { return parts[0] }
    var out = parts[0]
    for (i, p) in parts.dropFirst().enumerated() { out += (i < k.args.count ? k.args[i] : "") + p }
    return out
}

struct LocalizedKey: ExpressibleByStringInterpolation {
    var key = "", args: [String] = []
    init(stringLiteral v: String) { key = v }
    init(stringInterpolation i: Interpolation) { key = i.key; args = i.args }
    struct Interpolation: StringInterpolationProtocol {
        var key = "", args: [String] = []
        init(literalCapacity: Int, interpolationCount: Int) {}
        mutating func appendLiteral(_ s: String) { key += s }
        mutating func appendInterpolation<T>(_ v: T) { key += "%@"; args.append(String(describing: v)) }
    }
}
