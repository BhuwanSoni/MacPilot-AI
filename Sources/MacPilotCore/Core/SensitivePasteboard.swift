import AppKit
import Foundation

enum SensitivePasteboard {
    static let concealedType = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
    static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    static func makeItem(for value: String) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        item.setString(value, forType: .string)
        item.setData(Data([0]), forType: concealedType)
        item.setData(Data([0]), forType: transientType)
        return item
    }

    static func write(_ value: String, to pasteboard: NSPasteboard = .general) {
        pasteboard.clearContents()
        pasteboard.writeObjects([makeItem(for: value)])
    }
}
