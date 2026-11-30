import UIKit

/// A honey tree in the Gen 3/4 pixel style (drawn here, not downloaded): a big round tree with Honey slathered
/// on its trunk — like the Sinnoh honey trees, in Emerald's colours.
@MainActor
enum HoneyTreeSprite {
    private static let rows: [String] = [
        ".............ommmmmmo.............",
        "............ommmmmmmmo............",
        "........oooommmllllmmmoooo........",
        ".......ommmmmmlhhlllmmmmmmo.......",
        "......ommmmmmlhhhhlllmmmmmmo......",
        ".....ommllllllhhhhlllmmmmmmmo.....",
        "....ommllhhlldlhhllldmmmmmmmmo....",
        "....ommlhhhhldlllllldmmmmmmmmo....",
        "....ommlhhhhlldlllldmmmmmmmmmo....",
        "....ommllhhllllddddmmmmmmmmmmo....",
        "....ommdlllllldlllmmmmmmmmmmmo....",
        "....ommdlllllldllllmdmmmmmmdmo....",
        "...ommmmddllddlllllmdmmmmmmdmmo...",
        "..ommmllllmmmllllllmmdmmmmdmmmmo..",
        ".ommmlhhlllmmdlllldmmmddddmmmmmmo.",
        ".ommmlhhlllmmmdlldmmmmmmmmmmmmmmo.",
        ".ommmllllllmmmmmmmmmmmmddddddmmmo.",
        ".ommmdlllldmmmddddddmmddddddddmmo.",
        ".ommmmdlldddmddddddddmddddddddmmo.",
        ".ommmdddddddddddddddddddddddddmmo.",
        "..ommdddddddddddddddddddddddddmo..",
        "...omdddddddddddddddddddddddddo...",
        "....oddddddddddddddddddddddddo....",
        ".....oddddddddddddddddddddddo.....",
        "......odddddddddddddddddmmmo......",
        ".......ommddBsssssssssddmmo.......",
        "........omddBbbbbbbbbbddmo........",
        ".........oooBTTttttbbBooo.........",
        "............BTTttttbbB............",
        "............BTbttttbbB............",
        "............ByYYYYYYyB............",
        "............yYYwwYYYYy............",
        "............yYwYYYYYYy............",
        "...........yYYYwYYYYYYy...........",
        "...........yYYYYYYYYYYy...........",
        "...........yYYYYYYYYYYy...........",
        "............yYYYYYYYYy............",
        "............byYYYYYYyB............",
        "............BTyYYYYybB............",
        "............BTYtYttYbB............",
        "............BTYtyttYbB............",
        "...........bTTyttttYbbB...........",
        "...........BTTtbtttybbB...........",
        "..........BTTttttttbtbbB..........",
        "..........BTTttttttttbbb..........",
        "........sssssssssssssssssss......."
    ]
    private static let palette: [Character: UInt32] = [
        "o": 0x284830, "d": 0x397B4A, "m": 0x52A55A, "l": 0x7BD583, "h": 0xB4EE9C,
        "B": 0x4A2C14, "b": 0x7A4822, "t": 0xA46A34, "T": 0xC88C4C,
        "Y": 0xF8D040, "y": 0xE09820, "w": 0xFFF4A8, "s": 0x305838,
    ]
    static let width = 34, height = 46

    private static var cache: [Bool: UIImage] = [:]

    /// With or without Honey on the trunk.
    static func image(honey: Bool) -> UIImage {
        if let c = cache[honey] { return c }
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        let img = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: fmt).image { ctx in
            for (y, row) in rows.enumerated() {
                for (x, ch) in row.enumerated() {
                    var c = ch
                    if !honey, "Yyw".contains(c) { c = c == "y" ? "b" : "t" }      // bare trunk
                    guard let v = palette[c] else { continue }
                    UIColor(red: CGFloat(v >> 16 & 0xFF) / 255, green: CGFloat(v >> 8 & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1).setFill()
                    ctx.fill(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
        }
        cache[honey] = img
        return img
    }
}
