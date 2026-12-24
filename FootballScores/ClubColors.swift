import SwiftUI

/// A club's own colour, darkened where needed so white text on it is always readable.
@MainActor enum Club {
    typealias RGB = (red: Double, green: Double, blue: Double)
    private static var made: [Team.ID: Color] = [:]

    static func color(_ team: Team) -> Color {
        if let color = made[team.id] { return color }
        let rgb = rgb(for: team.id), color = Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
        made[team.id] = color
        return color
    }

    static func contrastWithWhite(_ rgb: RGB) -> Double { 1.05 / (luminance(rgb) + 0.05) }

    /// Clubs that aren't listed, such as newly promoted ones, get a neutral slate.
    static func rgb(for id: Team.ID) -> RGB {
        let (first, second) = colors[id] ?? (0x4A5568, 0x4A5568)
        let shirt = parts(first), isPale = luminance(shirt) >= 0.5, isPaleBlue = isPale && shirt.blue > shirt.red + 0.1
        // White and yellow shirts can't carry white text, so those clubs use their second colour.
        var rgb = isPale && !isPaleBlue && luminance(parts(second)) < 0.8 ? parts(second) : shirt
        // The feed gives many clubs the same glaring pure blue, so use a royal blue instead.
        if rgb.2 > 0.8, rgb.0 < 0.1, rgb.1 < 0.1 { rgb = (0.02, 0.28, 0.72) }
        if isPaleBlue {
            // Made richer at the same hue before it's darkened, or sky blue would turn grey.
            let most = max(rgb.0, rgb.1, rgb.2), range = most - min(rgb.0, rgb.1, rgb.2)
            func richer(_ part: Double) -> Double { 1 - 0.75 * (most - part) / range }
            rgb = (richer(rgb.0), richer(rgb.1), richer(rgb.2))
        } else {
            let grey = 0.3 * rgb.0 + 0.59 * rgb.1 + 0.11 * rgb.2
            rgb = (rgb.0 * 0.85 + grey * 0.15, rgb.1 * 0.85 + grey * 0.15, rgb.2 * 0.85 + grey * 0.15)
        }
        while contrastWithWhite(rgb) < 5.2 { rgb = (rgb.0 * 0.95, rgb.1 * 0.95, rgb.2 * 0.95) }
        return rgb
    }
    private static func parts(_ hex: Int) -> RGB {
        (Double(hex >> 16 & 255) / 255, Double(hex >> 8 & 255) / 255, Double(hex & 255) / 255)
    }
    private static func luminance(_ c: RGB) -> Double {
        func l(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * l(c.0) + 0.7152 * l(c.1) + 0.0722 * l(c.2)
    }
    /// Each club's first and second colours, from the score feed's team lists for 2026/27.
    static let colors: [String: (Int, Int)] = [
        "101": (0xffffff, 0xcd0000),
        "102": (0xffff00, 0x6cace4),
        "104": (0x990a2c, 0xF5F3E5),
        "1068": (0xca3624, 0x000000),
        "110": (0x00239c, 0xffffff),
        "114": (0x0677d2, 0xffffff),
        "11420": (0xffffff, 0x740c14),
        "124": (0xffee00, 0x272726),
        "132": (0xdc052d, 0x1a1a1a),
        "134": (0xffffff, 0xDA0308),
        "142": (0xef2f24, 0x000000),
        "148": (0xef2f24, 0x000000),
        "1538": (0xC8142F, 0x000000),
        "160": (0x011F68, 0xffffff),
        "166": (0xc2051b, 0xe2d3d7),
        "175": (0xE91514, 0x004c37),
        "21922": (0x000000, 0xFF1493),
        "2250": (0x008127, 0xffffff),
        "243": (0xffffff, 0xd81022),
        "244": (0x288A00, 0x0A422D),
        "2572": (0x4169E1, 0xFFFFFF),
        "2922": (0x0000ff, 0x7F1734),
        "2980": (0xFCEE33, 0xffffff),
        "306": (0xf28800, 0xffffff),
        "314": (0xC8142F, 0xc6d4db),
        "318": (0xffffff, 0x1D428A),
        "331": (0x0606fa, 0x005F60),
        "333": (0xf42727, 0xffffff),
        "334": (0x0000d4, 0x1a1a1a),
        "336": (0xf42727, 0x1a1a1a),
        "337": (0xf42727, 0x0f1c3f),
        "347": (0x0000fa, 0xc6d4db),
        "349": (0xf42727, 0xB57EDC),
        "352": (0xC8142F, 0xffffff),
        "357": (0x1D428A, 0xFFCD00),
        "358": (0xffffff, 0x1a1a1a),
        "359": (0xe20520, 0x003399),
        "360": (0xda020e, 0x4169E1),
        "361": (0x000000, 0x0B1B3D),
        "362": (0x660e36, 0x000000),
        "363": (0x144992, 0xFFFFFF),
        "364": (0xd11317, 0xFFFFFF),
        "365": (0x0000fa, 0x1a1a1a),
        "366": (0xEB172B, 0xFFB6C1),
        "367": (0xffffff, 0x0B1426),
        "368": (0x0606fa, 0xffffff),
        "369": (0xf42727, 0x87cced),
        "370": (0xffffff, 0xCC0000),
        "371": (0x7c2c3b, 0xF1E7E0),
        "372": (0xC8142F, 0x020202),
        "373": (0x0000fa, 0xF5F2DC),
        "374": (0xffffff, 0xabebc5),
        "3751": (0x288A00, 0x4B2B67),
        "376": (0xED1A3B, 0xf1ee13),
        "379": (0x6C1D45, 0x00FFFF),
        "380": (0xfdb913, 0x32A8DD),
        "381": (0xffff00, 0x1D428A),
        "382": (0x99c5ea, 0x000000),
        "383": (0x091453, 0xffff00),
        "384": (0x0202fb, 0x000000),
        "385": (0x0000fa, 0x1a1a1a),
        "388": (0x87cced, 0xffffff),
        "391": (0x091453, 0x007066),
        "392": (0x0000fa, 0xfe5442),
        "393": (0xc8102e, 0x1B3624),
        "394": (0xffffff, 0x87cced),
        "395": (0xffff00, 0x1D428A),
        "398": (0xf42727, 0x1D428A),
        "432": (0xaa0031, 0xffffff),
        "436": (0xffff00, 0xffffff),
        "437": (0x0000dd, 0xffa000),
        "4411": (0xffffff, 0x000000),
        "493": (0xff5900, 0x1a1a1a),
        "494": (0xdc1f26, 0x81c0ff),
        "510": (0x000080, 0xffffff),
        "521": (0x81c0ff, 0x1a1a1a),
        "570": (0x0081ff, 0xffffff),
        "83": (0x990000, 0xFCE38A),
        "85": (0x6cace4, 0x004996),
        "86": (0xffffff, 0x1B4D3E),
        "87": (0xffffff, 0x3B6C1A),
        "88": (0x3366CC, 0xC8142F),
        "887": (0xffff00, 0x000000),
        "89": (0x3366CC, 0x000000),
        "90": (0x3366CC, 0x000000),
        "93": (0xC8142F, 0x000000),
        "94": (0xffffff, 0xFF6F00),
        "96": (0x0000ff, 0xFFC0CB),
        "97": (0xcd0000, 0xffffff),
        "99": (0xb9e8f0, 0xD19CA4)
    ]
}
