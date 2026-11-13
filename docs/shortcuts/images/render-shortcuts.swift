#!/usr/bin/env swift
// Run from the repository root: swift scripts/render-shortcuts.swift [app]
import AppKit

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let app = CommandLine.arguments.dropFirst().first ?? "vscode"
struct PageSpec: Decodable { let columns: [[String]] }
struct SplitSpec: Decodable { let section: String; let at: Int; let titles: [String] }
struct AppSpec: Decodable {
    let name: String
    let pages: [PageSpec]
    let splits: [SplitSpec]?
    let functions: [String: String]?
    let keys: [String: String]?
    let notes: [String: String]?
}
let settings = try JSONDecoder().decode([String: AppSpec].self,
    from: Data(contentsOf: root.appendingPathComponent("scripts/shortcut-poster-text.json")))
let spec = settings[app]!
let source = root.appendingPathComponent("docs/shortcuts/\(app).md")
let output = root.appendingPathComponent("docs/shortcuts/images")
let markdown = try String(contentsOf: source, encoding: .utf8)
func plain(_ value: String) -> String {
    value.replacingOccurrences(of: "`` ` ``", with: "BACKQUOTE_LITERAL")
        .replacingOccurrences(of: "`", with: "")
        .replacingOccurrences(of: "**", with: "")
        .replacingOccurrences(of: "BACKQUOTE_LITERAL", with: "`")
        .replacingOccurrences(of: "\\|", with: "|")
        .trimmingCharacters(in: .whitespaces)
}
struct Shortcut { let id: String; let key: String; let function: String }
struct Section { let title: String; var rows: [Shortcut] = [] }
var sections: [Section] = []
let pipe = try NSRegularExpression(pattern: #"(?<!\\)\|"#)
var inTable = false
for line in markdown.components(separatedBy: .newlines) {
    if line.hasPrefix("## ") {
        sections.append(Section(title: String(line.dropFirst(3))))
        inTable = false
    } else if line.hasPrefix("|") && !sections.isEmpty {
        let ns = line as NSString
        let dividers = pipe.matches(in: line, range: NSRange(location: 0, length: ns.length))
        precondition(dividers.count == 3, "Expected two table columns: \(line)")
        let cells = (0..<2).map { i in
            plain(ns.substring(with: NSRange(location: dividers[i].range.location + 1,
                length: dividers[i + 1].range.location - dividers[i].range.location - 1)))
        }
        if cells == ["快捷键", "功能"] { inTable = true; continue }
        if !inTable || cells.allSatisfy({ $0.allSatisfy { "-: ".contains($0) } }) { continue }
        let section = sections.count - 1
        let row = sections[section].rows.count
        sections[section].rows.append(Shortcut(id: "\(app):\(section):\(row)",
            key: spec.keys?[cells[0]] ?? cells[0], function: spec.functions?[cells[1]] ?? cells[1]))
    } else { inTable = false }
}
sections.removeAll { $0.rows.isEmpty }
let originalIDs = sections.flatMap { $0.rows.map { $0.id } }
for split in spec.splits ?? [] {
    let index = sections.firstIndex { $0.title == split.section }!
    let section = sections[index]
    precondition(split.at > 0 && split.at < section.rows.count && split.titles.count == 2)
    sections.replaceSubrange(index...index, with: [
        Section(title: split.titles[0], rows: Array(section.rows[..<split.at])),
        Section(title: split.titles[1], rows: Array(section.rows[split.at...]))
    ])
}
precondition(sections.flatMap { $0.rows.map { $0.id } } == originalIDs, "Splitting cards must preserve every shortcut")
let allTitles = spec.pages.flatMap { $0.columns.flatMap { $0 } }
precondition(Set(allTitles) == Set(sections.map { $0.title }) && allTitles.count == sections.count,
             "Page plan must include every section exactly once")
let sectionNumbers = Dictionary(uniqueKeysWithValues: allTitles.enumerated().map { ($0.element, $0.offset + 1) })
let total = originalIDs.count
let width: CGFloat = 3840
let top: CGFloat = 225, bottom: CGFloat = 2094
let batchHeight = bottom - top + 26
let height: CGFloat = 2160 + batchHeight * CGFloat(spec.pages.count - 1)
let margin: CGFloat = 68, gap: CGFloat = 26
let keyWidth: CGFloat = ["lazygit", "yazi"].contains(app) ? 195 : 292
let inset: CGFloat = 25
let accents = ["#53d8f8", "#b7a1ff", "#7be0bd", "#ffc77a"]
let notes = spec.notes ?? [:]

func color(_ hex: String) -> NSColor {
    let n = Int(hex.dropFirst(), radix: 16)!
    return NSColor(srgbRed: CGFloat((n >> 16) & 255) / 255,
                   green: CGFloat((n >> 8) & 255) / 255,
                   blue: CGFloat(n & 255) / 255, alpha: 1)
}
func font(_ size: CGFloat, _ weight: NSFont.Weight = .regular, mono: Bool = false) -> NSFont {
    mono ? NSFont.monospacedSystemFont(ofSize: size, weight: weight) : NSFont.systemFont(ofSize: size, weight: weight)
}
func measure(_ text: String, _ size: CGFloat, mono: Bool = false) -> CGFloat {
    (text as NSString).size(withAttributes: [.font: font(size, mono: mono)]).width
}
func wrap(_ text: String, _ size: CGFloat, width: CGFloat) -> [String] {
    var result: [String] = [], current = ""
    for character in text {
        let next = current + String(character)
        if !current.isEmpty && measure(next, size) > width {
            result.append(current); current = String(character)
        } else { current = next }
    }
    if !current.isEmpty { result.append(current) }
    return result
}
func keyLabel(_ raw: String) -> String {
    var key = raw
    let ranges = try! NSRegularExpression(pattern: #"Cmd\+1\s*…\s*Cmd\+([89])"#)
    key = ranges.stringByReplacingMatches(in: key, range: NSRange(key.startIndex..., in: key), withTemplate: "⌘ 1–$1")
    for (from, to) in [("Page Down", "PgDn"), ("Page Up", "PgUp"), ("Backspace", "⌫"),
                      ("反引号", "`"), ("Cmd", "⌘"), ("Ctrl", "⌃"), ("Option", "⌥"),
                      ("Shift", "⇧"), ("Enter", "↵"), ("Delete", app == "lazygit" ? "⌦" : "⌫"),
                      ("Tab", "⇥"), ("Space", "Space"), ("Fn", "fn")] {
        key = key.replacingOccurrences(of: from, with: to)
    }
    // Keep literal '+' keys intact, such as Cmd++ and Lazygit's standalone '+'.
    let plus = try! NSRegularExpression(pattern: #"(⌘|⌃|⌥|⇧|fn)\+"#)
    key = plus.stringByReplacingMatches(in: key, range: NSRange(key.startIndex..., in: key), withTemplate: "$1 ")
    return key
}
struct RowLayout { let id: String; let key: [String]; let keySize: CGFloat; let function: [String]; let height: CGFloat }
struct CardLayout { let index: Int; let rows: [RowLayout]; let note: [String]; let title: [String]; let headerHeight: CGFloat; let height: CGFloat }

let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width), pixelsHigh: Int(height),
                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
let native = NSGraphicsContext(bitmapImageRep: bitmap)!
let context = native.cgContext
context.translateBy(x: 0, y: height); context.scaleBy(x: 1, y: -1)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
context.setAllowsAntialiasing(true)
var svg = ["<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(Int(width))\" height=\"\(Int(height))\" viewBox=\"0 0 \(Int(width)) \(Int(height))\">"]
func escape(_ text: String) -> String {
    text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
        .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
}
func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ fill: String,
          radius: CGFloat = 0, stroke: String? = nil) {
    let p = NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: radius, yRadius: radius)
    color(fill).setFill(); p.fill()
    if let stroke { color(stroke).setStroke(); p.lineWidth = 1; p.stroke() }
    svg.append("<rect x=\"\(x)\" y=\"\(y)\" width=\"\(w)\" height=\"\(h)\" rx=\"\(radius)\" fill=\"\(fill)\"\(stroke.map { " stroke=\"\($0)\"" } ?? "")/>")
}
func line(_ x: CGFloat, _ y: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ stroke: String, thickness: CGFloat = 1) {
    let p = NSBezierPath(); p.move(to: NSPoint(x: x, y: y)); p.line(to: NSPoint(x: x2, y: y2))
    color(stroke).setStroke(); p.lineWidth = thickness; p.stroke()
    svg.append("<path d=\"M\(x),\(y) L\(x2),\(y2)\" stroke=\"\(stroke)\" stroke-width=\"\(thickness)\"/>")
}
func text(_ value: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat, fill: String,
          weight: NSFont.Weight = .regular, mono: Bool = false) {
    let f = font(size, weight, mono: mono)
    (value as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [.font: f, .foregroundColor: color(fill)])
    let family = mono ? "SFMono-Regular, Menlo, monospace" : "-apple-system, BlinkMacSystemFont, PingFang SC, Helvetica Neue, sans-serif"
    let svgWeight = weight.rawValue >= NSFont.Weight.semibold.rawValue ? 600 : 400
    svg.append("<text x=\"\(x)\" y=\"\(y + f.ascender)\" font-family=\"\(family)\" font-size=\"\(size)\" font-weight=\"\(svgWeight)\" fill=\"\(fill)\">\(escape(value))</text>")
}

rect(0, 0, width, height, "#090f1b")
for x in stride(from: CGFloat(0), through: width, by: 64) { line(x, 0, x, height, "#101829") }
for y in stride(from: CGFloat(0), through: height, by: 64) { line(0, y, width, y, "#101829") }
rect(margin, 47, 8, 100, accents[0], radius: 4)
text(spec.name, margin + 28, 49, size: 86, fill: "#f2f6fc", weight: .bold)
let titleWidth = (spec.name as NSString).size(withAttributes: [.font: font(86, .bold)]).width
text("快捷键速查", margin + 28 + titleWidth + 35, 81, size: 45, fill: "#b5c4da", weight: .medium)
text("⌘ Command    ⌥ Option    ⌃ Control    ⇧ Shift    ⇥ Tab    ↵ Enter    ⌫ Backspace", margin, 168, size: 25, fill: "#a6b7cf")
line(margin, 209, width - margin, 209, "#26354b")

func renderPage(_ page: PageSpec, offset: CGFloat) -> Int {
    let columns = page.columns.map { titles in titles.map { title in sections.firstIndex { $0.title == title }! } }
    let cardWidth = (width - margin * 2 - gap * CGFloat(columns.count - 1)) / CGFloat(columns.count)
    let functionWidth = cardWidth - inset * 2 - keyWidth - 20
    var rowSpacing: CGFloat = 0
    func layout(_ size: CGFloat) -> [[CardLayout]] {
        columns.map { indices in
            indices.map { index in
                let rows = sections[index].rows.map { row in
                    let function = wrap(row.function, size, width: functionWidth)
                    let label = keyLabel(row.key)
                    var keySize = min(size, columns.count == 3 ? 29 : 25)
                    while measure(label, keySize, mono: true) + 24 > keyWidth && keySize > 22 { keySize -= 0.5 }
                    var keyLines: [String] = [], current = ""
                    for word in label.components(separatedBy: " ") {
                        let next = current.isEmpty ? word : current + " " + word
                        if !current.isEmpty && measure(next, keySize, mono: true) > keyWidth - 24 {
                            keyLines.append(current); current = word
                        } else { current = next }
                    }
                    if !current.isEmpty { keyLines.append(current) }
                    let keyHeight = CGFloat(keyLines.count) * keySize * 1.16 + 4
                    return RowLayout(id: row.id, key: keyLines, keySize: keySize, function: function,
                        height: max(columns.count == 3 ? 46 : 36, keyHeight + 6, CGFloat(function.count) * size * 1.2 + 6) + rowSpacing)
                }
                let title = wrap(sections[index].title, 30, width: cardWidth - 151)
                let headerHeight = CGFloat(title.count) * 37 + 31
                let note = notes[sections[index].title].map { wrap($0, 21, width: cardWidth - 66) } ?? []
                let noteHeight: CGFloat = note.isEmpty ? 0 : CGFloat(note.count) * 27 + 20
                return CardLayout(index: index, rows: rows, note: note, title: title, headerHeight: headerHeight,
                    height: headerHeight + rows.reduce(0) { $0 + $1.height } + noteHeight + 12)
            }
        }
    }
    func columnHeight(_ cards: [CardLayout]) -> CGFloat {
        cards.reduce(0) { $0 + $1.height } + CGFloat(cards.count - 1) * 20
    }
    var bodySize: CGFloat = columns.count == 3 ? 38 : 34
    var cards = layout(bodySize)
    while cards.map(columnHeight).max()! > bottom - top && bodySize > 26 {
        bodySize -= 0.5; cards = layout(bodySize)
    }
    precondition(cards.map(columnHeight).max()! <= bottom - top, "Content exceeds canvas: \(app) batch \(Int(offset / batchHeight) + 1), heights \(cards.map(columnHeight))")
    rowSpacing = min(18, cards.map { column in
        max(0, bottom - top - columnHeight(column) - 1) / CGFloat(column.reduce(0) { $0 + $1.rows.count })
    }.min()!)
    cards = layout(bodySize)
    print("\(app) batch \(Int(offset / batchHeight) + 1): column heights \(cards.map(columnHeight)); body \(bodySize)px")


    var drawn = 0
    for column in cards.indices {
        let x = margin + CGFloat(column) * (cardWidth + gap)
        let accent = accents[column]
        var y = top + offset
        for card in cards[column] {
            precondition(y + card.height <= bottom + offset)
            rect(x, y, cardWidth, card.height, "#101a2a", radius: 18, stroke: "#273448")
            rect(x + 23, y + 23, 4, 30, accent, radius: 2)
            text(String(format: "%02d", sectionNumbers[sections[card.index].title]!), x + 42, y + 27, size: 21, fill: accent, mono: true)
            for (j, title) in card.title.enumerated() {
                text(title, x + 85, y + 22 + CGFloat(j) * 37, size: 30, fill: "#eff4fc", weight: .semibold)
            }
            text(String(card.rows.count), x + cardWidth - 59, y + 28, size: 20, fill: "#647d9b", mono: true)
            line(x + inset, y + card.headerHeight - 8, x + cardWidth - inset, y + card.headerHeight - 8, "#28364a")
            var rowY = y + card.headerHeight
            for (i, row) in card.rows.enumerated() {
                let keyX = x + inset
                svg.append("<g data-row-id=\"\(row.id)\">")
                let pillWidth = row.key.map { measure($0, row.keySize, mono: true) }.max()! + 24
                precondition(pillWidth <= keyWidth + 0.1, "Shortcut does not fit: \(row.key)")
                let pillHeight = CGFloat(row.key.count) * row.keySize * 1.16 + 4
                let pillY = rowY + (row.height - pillHeight) / 2
                rect(keyX, pillY, pillWidth, pillHeight, "#1a293c", radius: 6, stroke: "#35485e")
                for (j, key) in row.key.enumerated() {
                    text(key, keyX + 12, pillY + 2 + CGFloat(j) * row.keySize * 1.16,
                         size: row.keySize, fill: accent, mono: true)
                }
                let functionY = rowY + (row.height - CGFloat(row.function.count) * bodySize * 1.2) / 2
                for (j, content) in row.function.enumerated() {
                    precondition(measure(content, bodySize) <= functionWidth + 0.1)
                    text(content, keyX + keyWidth + 20, functionY + CGFloat(j) * bodySize * 1.2,
                         size: bodySize, fill: "#cad7e8")
                }
                svg.append("</g>")
                rowY += row.height
                if i < card.rows.count - 1 { line(keyX + keyWidth + 20, rowY - 1, x + cardWidth - inset, rowY - 1, "#1b293c") }
                drawn += 1
            }
            if !card.note.isEmpty {
                line(x + inset, rowY + 5, x + cardWidth - inset, rowY + 5, "#28364a")
                text("·", x + inset, rowY + 15, size: 22, fill: accent)
                for (j, note) in card.note.enumerated() {
                    text(note, x + 44, rowY + 16 + CGFloat(j) * 27, size: 21, fill: "#8aa0bc")
                }
            }
            y += card.height + 20
        }
    }
    return drawn
}
let drawn = spec.pages.enumerated().reduce(0) { count, item in
    count + renderPage(item.element, offset: CGFloat(item.offset) * batchHeight)
}
precondition(drawn == total)
svg.append("</svg>")
NSGraphicsContext.restoreGraphicsState()
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
let basename = "\(app)-shortcuts"
let png = output.appendingPathComponent("\(basename)-4k.png")
try bitmap.representation(using: .png, properties: [:])!.write(to: png)
try svg.joined(separator: "\n").write(to: output.appendingPathComponent("\(basename).svg"), atomically: true, encoding: .utf8)
print("Rendered \(drawn) shortcuts / \(sections.count) categories; \(Int(width))×\(Int(height))")
print(png.path)
