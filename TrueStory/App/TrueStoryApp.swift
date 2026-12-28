import SwiftUI

@main
struct TrueStoryApp: App {
    @UIApplicationDelegateAdaptor(ReminderAppDelegate.self) private var appDelegate
    @StateObject private var notes = NoteStore()
    @StateObject private var memos = MemoStore()
    @StateObject private var glyphs = GlyphStore()
    @StateObject private var references = YorubaReferenceStore()

    init() {
        AppFont.configureUIKit()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(notes)
                .environmentObject(memos)
                .environmentObject(glyphs)
                .environmentObject(references)
                .appStyle()
        }
    }
}
