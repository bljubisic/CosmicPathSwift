//
//  ArtworkExportTests.swift
//  CosmicPathSwiftTests
//
//  Issue #33: App Store header and search results images. Sizes follow App
//  Store Connect's creative asset specifications; the safe areas were measured
//  from Apple's templates.
//

import Testing
import Foundation
import SwiftUI
@testable import CosmicPathSwift

struct ArtworkAssetTests {

    @Test func headerIs21by9At3840() {
        #expect(ArtworkAsset.header.pixelSize == CGSize(width: 3840, height: 1646))
    }

    @Test func searchResultsIs3by2AtMaximum() {
        #expect(ArtworkAsset.searchResults.pixelSize == CGSize(width: 3840, height: 2560))
    }

    /// Rendering at `pointSize` × `renderScale` must give the exact pixel size.
    @Test(arguments: ArtworkAsset.allCases)
    func pointSizeTimesScaleIsPixelSize(asset: ArtworkAsset) {
        #expect(asset.pointSize.width * asset.renderScale == asset.pixelSize.width)
        #expect(asset.pointSize.height * asset.renderScale == asset.pixelSize.height)
    }

    /// Apple's safe areas are centred; the fit relies on that.
    @Test(arguments: ArtworkAsset.allCases)
    func safeAreaIsCentredInsideTheImage(asset: ArtworkAsset) {
        let bounds = CGRect(origin: .zero, size: asset.pixelSize)
        #expect(bounds.contains(asset.safeArea))
        #expect(abs(asset.safeArea.midX - bounds.midX) <= 1)
        #expect(abs(asset.safeArea.midY - bounds.midY) <= 1)
    }
}

@MainActor
struct ArtworkFitTests {

    private func makeViewModel(_ scenario: AppScenario) -> SimulationViewModel {
        let vm = SimulationViewModel { MockSimulationEngine(bodies: $0.bodies) }
        vm.config = scenario.config
        vm.setup(canvasSize: CGSize(width: 440, height: 956))
        return vm
    }

    /// After fitting, every body lies inside the safe area (in points).
    @Test(arguments: ArtworkAsset.allCases)
    func bodiesFitInsideSafeArea(asset: ArtworkAsset) {
        for scenario in [AppScenario.figureEight, .blackHoleVisual, .lagrange] {
            let vm = makeViewModel(scenario)
            vm.resizeCanvas(asset.pointSize)
            vm.setViewportScale(ArtworkExport.fittingScale(vm, asset: asset))
            let safe = asset.safeArea.applying(CGAffineTransform(scaleX: 1 / asset.renderScale, y: 1 / asset.renderScale))
            for position in vm.bodyPositions {
                #expect(safe.insetBy(dx: -0.5, dy: -0.5).contains(position), "\(scenario) \(asset): \(position) outside \(safe)")
            }
        }
    }

    @Test func fittingScaleStaysInRange() {
        let vm = makeViewModel(.figureEight)
        for asset in ArtworkAsset.allCases {
            vm.resizeCanvas(asset.pointSize)
            #expect(ArtworkExport.viewportScaleRange.contains(ArtworkExport.fittingScale(vm, asset: asset)))
        }
    }

    // MARK: 3D (issue #46)

    private func makeWellViewModel(_ scenario: AppScenario, mode: CanvasViewMode, asset: ArtworkAsset) -> SimulationViewModel {
        let vm = SimulationViewModel { MockSimulationEngine(bodies: $0.bodies) }
        var config = scenario.config
        config.advanced.display.viewMode = mode
        vm.config = config
        vm.setup(canvasSize: asset.pointSize)
        return vm
    }

    /// The fitted layout the export draws: the wells' bottoms, trails and contours.
    private func fittedPoints(_ vm: SimulationViewModel, asset: ArtworkAsset) -> [CGPoint] {
        let scene = try! #require(vm.gravityWellScene)
        let zoom = ArtworkExport.fittingWellZoom(vm, asset: asset)
        let transformer = GravityWellLayout.transformer(
            scene: scene, size: asset.pointSize, azimuth: vm.cameraAzimuth,
            elevation: vm.wellCameraElevation, zoom: zoom)
        let mesh = GravityWellMesh.make(scene: scene, transformer: transformer)
        let shift = GravityWellLayout.verticalShift(mesh: mesh, size: asset.pointSize, contentInsets: EdgeInsets())
        return ArtworkExport.fitPoints(of: mesh).map { CGPoint(x: $0.x, y: $0.y + shift) }
    }

    @Test(arguments: ArtworkAsset.allCases, [CanvasViewMode.threeD, .split])
    func wellsFitInsideSafeArea(asset: ArtworkAsset, mode: CanvasViewMode) {
        for scenario in [AppScenario.probe, .figureEight, .blackHoleVisual, .pythagorean] {
            let vm = makeWellViewModel(scenario, mode: mode, asset: asset)
            let safe = asset.safeArea.applying(CGAffineTransform(scaleX: 1 / asset.renderScale, y: 1 / asset.renderScale))
            for point in fittedPoints(vm, asset: asset) {
                #expect(safe.insetBy(dx: -0.5, dy: -0.5).contains(point), "\(scenario) \(asset) \(mode): \(point) outside \(safe)")
            }
        }
    }

    @Test func wellZoomStaysInItsRange() {
        for asset in ArtworkAsset.allCases {
            let vm = makeWellViewModel(.figureEight, mode: .threeD, asset: asset)
            #expect(WellCamera.zoomRange.contains(ArtworkExport.fittingWellZoom(vm, asset: asset)))
        }
    }

    @Test func wellZoomIsOneWithoutAScene() {
        let vm = makeWellViewModel(.figureEight, mode: .twoD, asset: .header)
        #expect(vm.gravityWellScene == nil)
        #expect(ArtworkExport.fittingWellZoom(vm, asset: .header) == 1)
    }

    @Test func wellModesUseTheSheetForArtwork() {
        #expect(!ArtworkExport.rendersWellSheet(for: .twoD))
        #expect(ArtworkExport.rendersWellSheet(for: .split))
        #expect(ArtworkExport.rendersWellSheet(for: .threeD))
    }

    /// Zooming out by 2 halves every body's offset from the canvas centre.
    @Test func viewportScaleZoomsAboutTheCentre() {
        let vm = makeViewModel(.figureEight)
        let size = CGSize(width: 800, height: 400)
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        vm.resizeCanvas(size)
        let before = vm.bodyPositions
        vm.setViewportScale(2)
        for (old, new) in zip(before, vm.bodyPositions) {
            #expect(abs((new.x - center.x) * 2 - (old.x - center.x)) < 1e-6)
            #expect(abs((new.y - center.y) * 2 - (old.y - center.y)) < 1e-6)
        }
        vm.setViewportScale(1)
        #expect(vm.bodyPositions == before)
    }
}
