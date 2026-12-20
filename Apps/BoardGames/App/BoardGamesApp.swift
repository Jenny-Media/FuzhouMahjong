import SwiftUI

@main
struct BoardGamesApp: App {
    var body: some Scene {
        WindowGroup { BoardGamesRoot() }
    }
}

private struct BoardGamesRoot: View {
    @State private var incomingInvite: UUID?

    var body: some View {
        VStack {
            Text("同桌棋院").font(.largeTitle)
            if let incomingInvite {
                Text("棋局 \(String(incomingInvite.uuidString.prefix(4)))")
            }
        }
        .onOpenURL { url in
            if let id = BoardInvite.id(from: url) { incomingInvite = id }
        }
    }
}
