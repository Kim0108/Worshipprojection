import SwiftUI
import AppKit

@main
struct MacConsoleApp: App {
    @StateObject private var console = MacConsoleModel()

    var body: some Scene {
        WindowGroup("敬拜投影控制台") {
            MacConsoleView(console: console)
                .frame(minWidth: 650, minHeight: 560)
        }
        .defaultSize(width: 1200, height: 760)
        .commands {
            CommandMenu("投影") {
                Button("開始投影") { console.openProjection() }
                    .keyboardShortcut("p", modifiers: [.command, .shift])
                Button("停止投影") { console.output.close() }
                Divider()
                Button("上一張") { console.step(-1) }
                    .keyboardShortcut(.leftArrow, modifiers: [.command])
                Button("下一張") { console.step(1) }
                    .keyboardShortcut(.rightArrow, modifiers: [.command])
                Button("黑畫面") { console.toggleBlackout() }
                    .keyboardShortcut("b", modifiers: [.command, .shift])
            }
        }
    }
}
