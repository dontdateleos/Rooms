import SwiftUI
import WidgetKit

// The colours, posters and faces the widget draws with are in Shared/WidgetFaces.swift, so
// the app can show the same widget on its preview screen.

extension View {
    /// iOS 17 wants the widget's background declared; older systems just paint it
    @ViewBuilder func widgetGround(_ c: Color) -> some View {
        if #available(iOSApplicationExtension 17.0, *) { self.containerBackground(c, for: .widget) }
        else { self.background(c) }
    }
}
