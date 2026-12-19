import SwiftUI

@main
struct GemmaPocketApp: App {
    @StateObject private var vm = ChatViewModel()
    var body: some Scene {
        WindowGroup { ChatView(vm: vm).tint(Color(red: 0.13, green: 0.61, blue: 0.49)) }
    }
}
