import SwiftUI

struct TestCase: Identifiable {
    enum Kind {
        /// Runs by itself and decides the result.
        case automatic(() async throws -> String)
        /// Opens a page where a person decides the result.
        case page(() -> AnyView)
    }

    let id: String
    let title: String
    let icon: String
    /// What to do on the page. Empty for automatic tests.
    var steps = ""
    let kind: Kind

    var isAutomatic: Bool {
        if case .automatic = kind { true } else { false }
    }

    static func auto(_ id: String, _ title: String, _ icon: String, _ check: @escaping () async throws -> String) -> TestCase {
        TestCase(id: id, title: title, icon: icon, kind: .automatic(check))
    }

    static func page(_ id: String, _ title: String, _ icon: String, _ steps: String, @ViewBuilder _ content: @escaping () -> some View) -> TestCase {
        TestCase(id: id, title: title, icon: icon, steps: steps, kind: .page { AnyView(content()) })
    }
}

struct TestSection: Identifiable {
    let title: String
    let tests: [TestCase]
    var id: String { title }
}

@MainActor
enum TestCatalog {
    static let all = sections.flatMap(\.tests)

    static let sections: [TestSection] = [
        TestSection(title: "Quick checks", tests: [
            .auto("files", "Files", "doc", AutomaticChecks.files),
            .auto("sqlite", "Database", "cylinder.split.1x2", AutomaticChecks.sqlite),
            .auto("coredata", "Core Data", "square.stack.3d.up", AutomaticChecks.coreData),
            .auto("keychain", "Keychain", "key", AutomaticChecks.keychain),
            .auto("encryption", "Encryption", "lock", AutomaticChecks.encryption),
            .auto("internet", "Internet", "network", AutomaticChecks.internet),
            .auto("ocr", "Text in pictures", "text.viewfinder", AutomaticChecks.textInImages),
            .auto("language", "Language detection", "character.bubble", AutomaticChecks.language),
            .auto("gpu", "Graphics chip", "cpu", AutomaticChecks.gpu),
            .auto("qr", "QR codes", "qrcode", AutomaticChecks.qrCode),
            .auto("video-file", "Video reading", "film", AutomaticChecks.video),
            .auto("shared-data", "Shared app data", "folder.badge.person.crop", AutomaticChecks.sharedData),
            .auto("device", "Battery and storage", "battery.75percent", AutomaticChecks.device),
        ]),
        TestSection(title: "Touch and movement", tests: [
            .page("tap", "Tap and vibrate", "hand.tap", "Tap each button and feel the vibration. The count should stay after you close the app.") { TapPage() },
            .page("drag", "Drag and throw", "arrow.up.and.down.and.arrow.left.and.right", "Drag the ball, then throw it. It should bounce off the edges.") { DragPage() },
            .page("pinch", "Pinch and rotate", "arrow.up.left.and.arrow.down.right", "Use two fingers to resize and turn the card. Double-tap to reset it.") { PinchPage() },
            .page("multitouch", "Multi-touch", "hand.raised.fingers.spread", "Put up to five fingers on the screen. Each one should get a circle.") { MultiTouchPage() },
            .page("tilt", "Tilt to move", "iphone.gen3.radiowaves.left.and.right", "Tilt the iPhone to roll the ball into the ring.") { TiltPage() },
            .page("animation", "Animation", "sparkles", "The dots should move smoothly. Touch the screen to pull them in.") { AnimationPage() },
            .page("reorder", "Swipe and reorder", "line.3.horizontal", "Swipe a row to delete it. Tap Edit, then drag rows to move them.") { ReorderPage() },
            .page("draw", "Drawing", "pencil.tip.crop.circle", "Draw with your finger and try the tools.") { DrawPage() },
            .page("rotate", "Screen rotation", "rotate.right", "Turn off Orientation Lock, then turn the iPhone sideways.") { RotationPage() },
        ]),
        TestSection(title: "Video, sound and camera", tests: [
            .page("video", "Video playback", "play.rectangle", "Play the video with sound. Try skipping, full screen, picture in picture and AirPlay.") { VideoPage() },
            .page("stream", "Online video", "play.tv", "This plays one of Apple's sample streams. It needs internet.") { StreamPage() },
            .page("speech", "Read aloud", "speaker.wave.2", "Type something and listen.") { SpeakPage() },
            .page("record", "Record and play", "mic", "Record your voice, then play it back.") { RecordPage() },
            .page("dictation", "Speech to text", "waveform", "Tap Start and talk. Your words should appear.") { DictationPage() },
            .page("camera", "Camera", "camera", "Take a photo. It stays in this page.") { CameraPage() },
            .page("photos", "Photo library", "photo.on.rectangle", "Pick a photo, then save the test picture to your library.") { PhotosPage() },
            .page("scanner", "Scan text and codes", "barcode.viewfinder", "Point the camera at text, a QR code or a barcode.") { ScannerPage() },
            .page("ar", "Augmented reality", "arkit", "Move the iPhone slowly until it finds a surface, then tap to place a cube.") { ARPage() },
            .page("torch", "Torch", "flashlight.on.fill", "Turn it on and change the brightness.") { TorchPage() },
        ]),
        TestSection(title: "Sensors and location", tests: [
            .page("motion", "Motion sensors", "gyroscope", "Move the iPhone. The numbers should change.") { MotionPage() },
            .page("steps", "Steps and altitude", "figure.walk", "Allow access, then walk around or go up some stairs.") { StepsPage() },
            .page("proximity", "Proximity", "ear", "Cover the top of the screen. It should go dark and add one.") { ProximityPage() },
            .page("map", "Location and compass", "location", "Allow location. The map should show where you are.") { LocationPage() },
            .page("bluetooth", "Bluetooth", "antenna.radiowaves.left.and.right", "Nearby devices should appear. Many don't share a name.") { BluetoothPage() },
            .page("local-network", "Wi-Fi devices", "wifi", "Allow access. TVs, speakers and printers on your Wi-Fi may appear.") { LocalNetworkPage() },
        ]),
        TestSection(title: "Personal data", tests: [
            .page("faceid", "Face ID", "faceid", "Unlock with your face or passcode.") { FaceIDPage() },
            .page("contacts", "Contacts", "person.crop.circle", "Pick a contact. The app only sees the one you choose.") { ContactPage() },
            .page("calendar", "Calendar", "calendar", "Add the test event, or cancel.") { CalendarPage() },
            .page("reminders", "Reminders", "checklist", "This adds a reminder, checks it, then deletes it.") { RemindersPage() },
            .page("health", "Health", "heart", "Allow steps. Today's count should match the Health app.") { HealthPage() },
        ]),
        TestSection(title: "Outside the app", tests: [
            .page("notifications", "Notifications", "bell.badge", "Send one, lock the iPhone, then touch and hold it and try the buttons.") { NotificationsPage() },
            .page("live-activity", "Live Activity", "clock.badge", "Start it, then lock the iPhone. Taps should update it.") { LiveActivityPage() },
            .page("widgets", "Widgets", "square.grid.2x2", "Add the Test Results widget. It should match the number here.") { WidgetsPage() },
            .page("icons", "Icon customisation", "app.gift", "Choose an icon, then check your Home Screen.") { IconsPage() },
            .page("quick-actions", "Icon menu", "ellipsis.rectangle", "Go to the Home Screen, touch and hold the Test App icon, then choose Add a tap.") { QuickActionsPage() },
            .page("notch", "Notch panel", "rectangle.topthird.inset.filled", "Open the panel. It should grow out of the notch.") { NotchPage() },
            .page("search", "iPhone search", "magnifyingglass", "Add the item, then search the iPhone for Zebra Lighthouse.") { SearchPage() },
        ]),
        TestSection(title: "Working with other apps", tests: [
            .page("buddy-link", "Talk to Test Buddy", "arrow.left.arrow.right", "Send a message. Test Buddy should open. Reply from there to pass this test.") { BuddyLinkPage() },
            .page("buddy-data", "Share data with Test Buddy", "externaldrive.connected.to.line.below", "Add to the count here, then in Test Buddy. Both should show the same number.") { BuddyDataPage() },
            .page("share", "Share sheet", "square.and.arrow.up", "Share something to Test Buddy, then to another app.") { SharePage() },
            .page("clipboard", "Copy and paste", "doc.on.clipboard", "Do all three parts. You can also copy here and paste in Test Buddy.") { ClipboardPage() },
            .page("links", "Links and Shortcuts", "link", "Open other apps from here. To pass, run a shortcut that opens testapp://tap") { LinksPage() },
            .page("files-app", "Files app", "folder", "Save a file to the Files app, then open it again.") { FilesPage() },
            .page("compose", "Mail and Messages", "envelope", "Open each one. You can cancel without sending.") { ComposePage() },
            .page("web", "Web pages", "safari", "Try the page inside the app, then the Safari view.") { WebPage() },
            .page("print", "PDF and printing", "printer", "Look at the PDF, then open the print screen.") { PrintPage() },
        ]),
    ]
}
