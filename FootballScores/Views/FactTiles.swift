import SwiftUI

/// A calendar page with the day of a match.
struct DateTile: View {
    let date: Date

    var body: some View {
        VStack(spacing: 0) {
            Text(date.formatted(.dateTime.month(.abbreviated)).uppercased())
                .font(.system(size: z(9), weight: .bold)).foregroundStyle(.white)
                .frame(maxWidth: .infinity).frame(height: z(13)).background(Color(red: 0.8, green: 0.18, blue: 0.2))
            Text(date.formatted(.dateTime.day()))
                .font(.system(size: z(18), weight: .bold)).fontWidth(.condensed).foregroundStyle(.black)
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(.white)
        }
        .frame(width: z(36), height: z(36))
        .clipShape(.rect(cornerRadius: z(7)))
        // Keeps the white page visible on a white card.
        .overlay { RoundedRectangle(cornerRadius: z(7)).strokeBorder(.black.opacity(0.18)) }
    }
}

/// A football pitch.
struct PitchTile: View {
    var body: some View {
        Image(systemName: "sportscourt.fill").font(.system(size: z(19))).foregroundStyle(.white)
            .frame(width: z(46), height: z(36))
            .background(Color(red: 0.12, green: 0.52, blue: 0.28), in: .rect(cornerRadius: z(7)))
    }
}
