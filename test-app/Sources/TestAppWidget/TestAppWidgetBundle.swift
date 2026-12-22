import SwiftUI
import WidgetKit

@main
struct TestAppWidgetBundle: WidgetBundle {
    var body: some Widget {
        ResultsWidget()
        DayWidget()
        TestLiveActivity()
    }
}
