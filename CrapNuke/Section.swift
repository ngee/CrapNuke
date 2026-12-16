import SwiftUI

/// One entry in the sidebar, with its own colors and texts.
enum AppSection: String, CaseIterable, Identifiable {
    case smartScan, cleanup, largeFiles, uninstaller, spaceMap, duplicates, similarPhotos, photoClutter, browsers, speed

    var id: Self { self }

    var title: String {
        switch self {
        case .smartScan: "Crap Scan"
        case .cleanup: "Cleanup"
        case .largeFiles: "Large Files"
        case .uninstaller: "Uninstaller"
        case .spaceMap: "Space Map"
        case .duplicates: "Duplicates"
        case .similarPhotos: "Similar Photos"
        case .photoClutter: "Photo Clutter"
        case .browsers: "Browsers"
        case .speed: "Speed"
        }
    }

    var subtitle: String {
        switch self {
        case .smartScan: "One click to check your whole Mac."
        case .cleanup: "Find caches, logs and other leftover junk."
        case .largeFiles: "Track down big and forgotten files."
        case .uninstaller: "Remove apps together with their leftovers."
        case .spaceMap: "See what is filling up your disk."
        case .duplicates: "Find files you have more than once."
        case .similarPhotos: "Find shots that look nearly the same."
        case .photoClutter: "Screenshots, snapshots of receipts and blurry shots."
        case .browsers: "Clear caches, history and cookies."
        case .speed: "Tame login items and watch your system."
        }
    }

    var symbol: String {
        switch self {
        case .smartScan: "sparkles"
        case .cleanup: "trash"
        case .largeFiles: "shippingbox"
        case .uninstaller: "xmark.app"
        case .spaceMap: "chart.pie"
        case .duplicates: "doc.on.doc"
        case .similarPhotos: "photo.on.rectangle"
        case .photoClutter: "camera.viewfinder"
        case .browsers: "globe"
        case .speed: "bolt"
        }
    }

    var colors: [Color] {
        switch self {
        case .smartScan: [Color(red: 0.36, green: 0.11, blue: 0.62), Color(red: 0.09, green: 0.02, blue: 0.30)]
        case .cleanup: [Color(red: 0.04, green: 0.36, blue: 0.30), Color(red: 0.20, green: 0.66, blue: 0.40)]
        case .largeFiles: [Color(red: 0.55, green: 0.25, blue: 0.06), Color(red: 0.90, green: 0.54, blue: 0.16)]
        case .uninstaller: [Color(red: 0.07, green: 0.22, blue: 0.52), Color(red: 0.14, green: 0.52, blue: 0.84)]
        case .spaceMap: [Color(red: 0.03, green: 0.30, blue: 0.42), Color(red: 0.10, green: 0.62, blue: 0.68)]
        case .duplicates: [Color(red: 0.24, green: 0.18, blue: 0.56), Color(red: 0.46, green: 0.42, blue: 0.90)]
        case .similarPhotos: [Color(red: 0.45, green: 0.10, blue: 0.40), Color(red: 0.86, green: 0.34, blue: 0.62)]
        case .photoClutter: [Color(red: 0.34, green: 0.22, blue: 0.08), Color(red: 0.68, green: 0.50, blue: 0.18)]
        case .browsers: [Color(red: 0.05, green: 0.24, blue: 0.36), Color(red: 0.16, green: 0.46, blue: 0.62)]
        case .speed: [Color(red: 0.52, green: 0.08, blue: 0.16), Color(red: 0.90, green: 0.30, blue: 0.26)]
        }
    }
}
