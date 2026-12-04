// Blurred, slowly animated gradient built from artwork colours.
// Used behind the full player (and later album / playlist headers).

import SwiftUI

struct ArtworkBackground: View {
    let colors: [Color]
    var opacity: Double = 0.35

    /// The mesh needs exactly 25 colours (5×5), so repeat what we have.
    private var meshColors: [Color] {
        guard colors.count >= 2 else { return [] }
        return (0..<25).map { colors[$0 % colors.count] }
    }

    var body: some View {
        ZStack {
            Rectangle()
                .fill(Color.black)

            if colors.count == 1 {
                Rectangle()
                    .fill(colors[0])
                    .opacity(opacity)
            } else if colors.count >= 2 {
                AnimatedMeshGradientView(colors: .constant(meshColors), amplify: 0.25)
                    .blur(radius: 30)
                    .opacity(opacity)
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 1.2), value: colors.count)
    }
}
