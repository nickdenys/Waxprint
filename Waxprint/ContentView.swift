import SwiftUI

struct ContentView: View {
    var body: some View {
        ContentUnavailableView(
            "Waxprint",
            systemImage: "record.circle",
            description: Text("Scan a record to find its exact pressing.")
        )
    }
}

#Preview {
    ContentView()
}
