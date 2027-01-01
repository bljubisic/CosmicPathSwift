//
//  ArtworkExport.swift
//  CosmicPathSwift
//
//  Debug-only App Store creative assets (issue #33): the product page header
//  (21:9, 3840 × 1646) and the search results image (3:2, 3840 × 2560).
//  Launch with `-screenshotScene <name> -artworkExport YES`. Once the scene
//  freezes at its capture moment, the canvas is re-projected at each asset's
//  size and rendered offscreen, with no overlays and no app chrome, to
//  Documents/artwork/<scene>-<asset>.png. `AppStore/capture-screenshots.sh
//  --artwork` copies them out. Not compiled into Release builds.
//
//  Each image is zoomed so the scene's trails and bodies fill about 90% of
//  Apple's art safe area (measured from Apple's templates; the only part shown
//  on every device), while the spacetime grid fills the crop margins.
//

#if DEBUG
import SwiftUI
import UIKit
import os

/// An App Store creative asset size.
enum ArtworkAsset: String, CaseIterable {
    /// Product page header, 21:9.
    case header
    /// Search results image, 3:2 (the maximum size).
    case searchResults

    /// Final size in pixels (App Store Connect's creative asset specifications).
    var pixelSize: CGSize {
        switch self {
        case .header: return CGSize(width: 3840, height: 1646)
        case .searchResults: return CGSize(width: 3840, height: 2560)
        }
    }

    /// Art safe area in pixels, measured from Apple's Photoshop templates
    /// (creative_assets-product_page_header_template / search_results_template).
    var safeArea: CGRect {
        switch self {
        case .header: return CGRect(x: 1097, y: 493, width: 1646, height: 661)
        case .searchResults: return CGRect(x: 836, y: 765, width: 2168, height: 1030)
        }
    }

    /// Render scale: points × scale = pixels, chosen so lines and glows keep
    /// their in-app weight where the asset is shown. On iPhone the header is
    /// cropped to about its safe area across the screen (≈ 4 px per point); a
    /// search result card spans the whole 3:2 image across the screen (≈ 10).
    var renderScale: CGFloat {
        switch self {
        case .header: return 4
        case .searchResults: return 8
        }
    }

    /// Share of the safe area the scene fills.
    static let safeAreaFill: CGFloat = 0.9

    /// Canvas size in points.
    var pointSize: CGSize {
        CGSize(width: pixelSize.width / renderScale, height: pixelSize.height / renderScale)
    }
}

enum ArtworkExport {
    private static let logger = Logger(subsystem: "CosmicPathSwift", category: "ArtworkExport")

    /// Whether `-artworkExport YES` was passed.
    static var isRequested: Bool {
        UserDefaults.standard.bool(forKey: "artworkExport")
    }

    /// Folder the PNGs are written to (the app's Documents/artwork).
    static var outputDirectory: URL {
        URL.documentsDirectory.appending(path: "artwork", directoryHint: .isDirectory)
    }

    /// Renders every asset for the frozen `viewModel`, then restores `canvasSize`.
    @MainActor
    static func export(_ viewModel: SimulationViewModel, name: String, canvasSize: CGSize) {
        // Simulation only: no centre-of-mass marker, no habitable zone.
        viewModel.config.advanced.display.showCenterOfMass = false
        viewModel.setHabitableZoneVisible(false)
        let originalWellZoom = viewModel.wellCamera.zoom
        do {
            try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
            for asset in ArtworkAsset.allCases {
                try render(viewModel, asset: asset, to: outputDirectory.appending(path: "\(name)-\(asset.rawValue).png"))
            }
        } catch {
            logger.error("Artwork export for \(name, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
        }
        viewModel.setViewportScale(1)
        viewModel.wellCamera.setZoom(originalWellZoom)
        viewModel.resizeCanvas(canvasSize)
    }

    /// Re-projects the simulation at `asset`'s size and writes an opaque PNG.
    @MainActor
    private static func render(_ viewModel: SimulationViewModel, asset: ArtworkAsset, to url: URL) throws {
        let size = asset.pointSize
        viewModel.setViewportScale(1)
        viewModel.resizeCanvas(size)
        applyFit(to: viewModel, asset: asset)
        let content = ZStack {
            // The canvas background is 95% black; App Store assets can't have alpha.
            Color.black
            artwork(for: viewModel, asset: asset, size: size)
        }
        .frame(width: size.width, height: size.height)
        .environment(\.colorScheme, .dark)

        let renderer = ImageRenderer(content: content)
        renderer.scale = asset.renderScale
        renderer.isOpaque = true
        guard let image = renderer.uiImage, let data = image.pngData() else {
            throw ArtworkExportError.renderFailed(asset)
        }
        try data.write(to: url, options: .atomic)
        logger.info("Wrote \(url.lastPathComponent, privacy: .public)")
    }
}

extension ArtworkExport {
    /// The picture for `asset`: the 2D orbit canvas, or (issue #46) the gravity-well
    /// sheet for Split and 3D scenes. The artwork has no room for a second panel,
    /// so Split is shown as the sheet alone. No overlays, caption or controls.
    @MainActor @ViewBuilder
    fileprivate static func artwork(for viewModel: SimulationViewModel, asset: ArtworkAsset, size: CGSize) -> some View {
        if rendersWellSheet(for: viewModel.config.advanced.display.viewMode) {
            GravityWellView(viewModel: viewModel, canvasSize: .constant(size), drivesSimulation: false,
                            showsFormulas: false, showsEventBanner: false, showsOverlays: false,
                            showsDepthCaption: false, sheetScale: sheetScale)
        } else {
            SimulationCanvasView(viewModel: viewModel, canvasSize: .constant(size), showsOverlays: false)
        }
    }

    /// Zooms the view model so the scene fills the safe area: the sheet's camera
    /// for well views, the viewport for the orbit canvas. Done before the view is
    /// built, so nothing changes state while SwiftUI renders.
    @MainActor
    fileprivate static func applyFit(to viewModel: SimulationViewModel, asset: ArtworkAsset) {
        if rendersWellSheet(for: viewModel.config.advanced.display.viewMode) {
            viewModel.wellCamera.setZoom(fittingWellZoom(viewModel, asset: asset), within: wellZoomRange)
        } else {
            viewModel.setViewportScale(fittingScale(viewModel, asset: asset))
        }
    }

    /// Zoom bounds of the artwork's sheet. Wider than the pinch range, so long
    /// trails (the Pythagorean problem) still fit the safe area.
    static let wellZoomRange: ClosedRange<Double> = 0.2...3

    /// How much wider than in the app the artwork's sheet is, so its grid runs
    /// past the crop edges of the wide header and search images.
    static let sheetScale = 6.0

    /// Whether `mode` is exported as the gravity-well sheet.
    static func rendersWellSheet(for mode: CanvasViewMode) -> Bool { mode != .twoD }

    /// Zoom bounds, so a tiny trail (a plunge) or a far-flung body can't
    /// blow the scene up or shrink it to a dot.
    static let viewportScaleRange: ClosedRange<Double> = 0.4...4

    /// Viewport scale that fits the projected trails and bodies into the safe area.
    /// The projection is linear about the canvas centre, so scaling by `s` divides
    /// every offset from the centre by `s`.
    @MainActor
    static func fittingScale(_ viewModel: SimulationViewModel, asset: ArtworkAsset) -> Double {
        let points = viewModel.bodyTrails.flatMap { $0 } + viewModel.bodyPositions
        guard !points.isEmpty else { return 1 }
        let center = CGPoint(x: asset.pointSize.width / 2, y: asset.pointSize.height / 2)
        let maxDX = points.map { abs($0.x - center.x) }.max() ?? 0
        let maxDY = points.map { abs($0.y - center.y) }.max() ?? 0
        let halfSafeWidth = asset.safeArea.width / asset.renderScale / 2 * ArtworkAsset.safeAreaFill
        let halfSafeHeight = asset.safeArea.height / asset.renderScale / 2 * ArtworkAsset.safeAreaFill
        let scale = max(maxDX / halfSafeWidth, maxDY / halfSafeHeight)
        return min(max(Double(scale), viewportScaleRange.lowerBound), viewportScaleRange.upperBound)
    }
}

extension ArtworkExport {
    /// The points of `mesh` the fit keeps inside the safe area: where the bodies
    /// sit, their trails and the contours of their wells. The grid is left out,
    /// so it can fill the crop margins.
    static func fitPoints(of mesh: GravityWellMesh) -> [CGPoint] {
        mesh.bodyPoints + mesh.trails.flatMap { $0 } + mesh.contours.flatMap(\.points)
    }

    /// Well-camera zoom that fits `fitPoints` into the safe area. Points are laid
    /// out as `GravityWellView` does: elevation and azimuth as they are, centred
    /// vertically on the sheet. Zooming by `z` multiplies every offset from the
    /// canvas centre (and from the sheet's middle) by `z`, so the fit is direct.
    @MainActor
    static func fittingWellZoom(_ viewModel: SimulationViewModel, asset: ArtworkAsset) -> Double {
        guard let scene = viewModel.gravityWellScene else { return 1 }
        let size = asset.pointSize
        let transformer = GravityWellLayout.transformer(
            scene: scene, size: size, azimuth: viewModel.cameraAzimuth,
            elevation: viewModel.wellCameraElevation, zoom: 1)
        let mesh = GravityWellMesh.make(scene: scene, transformer: transformer, sheetScale: sheetScale)
        let points = fitPoints(of: mesh)
        guard let bounds = mesh.verticalBounds, !points.isEmpty else { return 1 }
        let sheetMiddle = (bounds.lowerBound + bounds.upperBound) / 2
        let maxDX = points.map { abs($0.x - size.width / 2) }.max() ?? 0
        let maxDY = points.map { abs($0.y - sheetMiddle) }.max() ?? 0
        let halfSafeWidth = asset.safeArea.width / asset.renderScale / 2 * ArtworkAsset.safeAreaFill
        let halfSafeHeight = asset.safeArea.height / asset.renderScale / 2 * ArtworkAsset.safeAreaFill
        let zoom = min(halfSafeWidth / max(maxDX, 1e-6), halfSafeHeight / max(maxDY, 1e-6))
        return min(max(Double(zoom), wellZoomRange.lowerBound), wellZoomRange.upperBound)
    }
}

enum ArtworkExportError: LocalizedError {
    case renderFailed(ArtworkAsset)

    var errorDescription: String? {
        switch self {
        case .renderFailed(let asset): return "Could not render the \(asset.rawValue) image."
        }
    }
}
#endif
