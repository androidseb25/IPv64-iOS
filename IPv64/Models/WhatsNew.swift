//
//  WhatsNew.swift
//  IPv64.net
//
//  Created by Sebastian Rank on 13.02.26.
//

import Foundation
import Combine

struct WhatsNew : Codable {
    var id = UUID()
    var imageName: String
    var title: String
    var subtitle: String
    var assetIcon: Bool
    
    enum CodingKeys: String, CodingKey {
        case imageName = "imageName"
        case title = "title"
        case subtitle = "subtitle"
        case assetIcon = "assetIcon"
    }
    
    init(imageName: String = "", title: String = "", subtitle: String = "", assetIcon: Bool = false) {
        self.imageName = imageName
        self.title = title
        self.subtitle = subtitle
        self.assetIcon = assetIcon
    }
}

extension WhatsNew {
    /// Entries of the current version (shared by WhatsNewView and WhatsNewView26).
    static var current: [WhatsNew] {
        [
            WhatsNew(imageName: "bell.badge", title: String(localized: "Notifications"), subtitle: String(localized: "Tapping a notification removes only that one. The others stay in Notification Center, and the badge counts them.")),
            WhatsNew(imageName: "clock.arrow.circlepath", title: String(localized: "Alarm history"), subtitle: String(localized: "The bell in Healthchecks shows the recent alarms of your checks, grouped by day.")),
            WhatsNew(imageName: "server.rack", title: String(localized: "DNS64"), subtitle: String(localized: "An old upstream error no longer looks like a current problem. Tap a server to see its recent errors.")),
            WhatsNew(imageName: "square.grid.2x2", title: String(localized: "DNS64 widget"), subtitle: String(localized: "Choose 1 hour, 24 hours or 7 days, and see the block rate in percent.")),
            WhatsNew(imageName: "point.3.connected.trianglepath.dotted", title: String(localized: "Nodes"), subtitle: String(localized: "The app finds nodes in your network and helps you connect them directly.")),
        ]
    }
}

enum ActiveSheet: Identifiable {
    case whatsnew
    
    var id: Int {
        hashValue
    }
}
