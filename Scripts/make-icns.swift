import Foundation

let arguments = CommandLine.arguments
guard arguments.count == 3 else {
    fputs("usage: make-icns.swift <iconset-dir> <output.icns>\n", stderr)
    exit(2)
}
let iconset = URL(fileURLWithPath: arguments[1], isDirectory: true)
let output = URL(fileURLWithPath: arguments[2])
let entries: [(String, String)] = [
    ("icp4", "icon_16x16.png"),
    ("icp5", "icon_32x32.png"),
    ("icp6", "icon_32x32@2x.png"),
    ("ic07", "icon_128x128.png"),
    ("ic08", "icon_256x256.png"),
    ("ic09", "icon_512x512.png"),
    ("ic10", "icon_512x512@2x.png")
]

func appendBE32(_ value: UInt32, to data: inout Data) {
    data.append(UInt8((value >> 24) & 0xFF))
    data.append(UInt8((value >> 16) & 0xFF))
    data.append(UInt8((value >> 8) & 0xFF))
    data.append(UInt8(value & 0xFF))
}

var chunks = Data()
for (type, filename) in entries {
    let url = iconset.appendingPathComponent(filename)
    guard let png = try? Data(contentsOf: url) else {
        fputs("missing icon image: \(url.path)\n", stderr)
        exit(1)
    }
    chunks.append(type.data(using: .ascii)!)
    appendBE32(UInt32(png.count + 8), to: &chunks)
    chunks.append(png)
}

var icns = Data("icns".utf8)
appendBE32(UInt32(chunks.count + 8), to: &icns)
icns.append(chunks)
try icns.write(to: output, options: .atomic)
print("Generated \(output.path)")
