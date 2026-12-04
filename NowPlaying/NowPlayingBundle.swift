// Made by Lumaa
// Cider Remote Connect: the Live Activity was removed; the app uses iOS's own
// Now Playing (Control Center, lock screen, Dynamic Island) instead.

import WidgetKit
import SwiftUI

@main
struct NowPlayingBundle: WidgetBundle {
    var body: some Widget {
        // Control Center controls
        PlayPauseControl()
        TimeTrackControl()
    }
}
