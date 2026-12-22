import SwiftUI
import WidgetKit

@main
struct TestAppWidgetBundle: WidgetBundle {
    var body: some Widget {
        DayWidget()
        TestLiveActivity()
    }
}
