//
//  ScreenshotSceneViewTests.swift
//  CosmicPathSwiftTests
//
//  Issue #46: screenshot scenes state their view mode and whether they open
//  the Info sheet. Debug only, like `ScreenshotScene` itself.
//

#if DEBUG
import Testing
import Foundation
@testable import CosmicPathSwift

struct ScreenshotSceneViewTests {

    @Test func rawValuesAreUnique() {
        let names = ScreenshotScene.allCases.map(\.rawValue)
        #expect(Set(names).count == names.count)
    }

    @Test(arguments: [
        (ScreenshotScene.probe3D, CanvasViewMode.threeD),
        (.figureEight3D, .threeD),
        (.blackHoleSplit, .split),
        (.pythagoreanSplit, .split),
        (.blackHoleInfo, .twoD),
        (.planetDisruption, .twoD),
        (.figureEight, .twoD),
    ])
    func sceneViewMode(scene: ScreenshotScene, expected: CanvasViewMode) {
        #expect(scene.viewMode == expected)
    }

    @Test func onlyTheInfoSceneOpensTheInfoSheet() {
        for scene in ScreenshotScene.allCases {
            #expect(scene.opensInfoSheet == (scene == .blackHoleInfo), "\(scene)")
        }
    }

    /// 2D and 3D shots of one scenario share a setup but not a name.
    @Test func viewVariantsShareTheirScenario() {
        #expect(ScreenshotScene.figureEight3D.scenario == ScreenshotScene.figureEight.scenario)
        #expect(ScreenshotScene.probe3D.scenario == ScreenshotScene.probeRosette.scenario)
        #expect(ScreenshotScene.blackHoleSplit.scenario == ScreenshotScene.blackHoleVisual.scenario)
        #expect(ScreenshotScene.blackHoleInfo.scenario == ScreenshotScene.blackHoleVisual.scenario)
        #expect(ScreenshotScene.pythagoreanSplit.scenario == ScreenshotScene.pythagoreanEjection.scenario)
    }

    /// `run(_:)` keeps the user's view mode, so the scene's mode must be set
    /// on the view model beforehand and survive the run.
    @MainActor
    @Test func sceneViewModeSurvivesRun() {
        let vm = SimulationViewModel { MockSimulationEngine(bodies: $0.bodies) }
        let scene = ScreenshotScene.figureEight3D
        vm.config.advanced.display.viewMode = scene.viewMode
        vm.run(scene.config, canvasSize: CGSize(width: 440, height: 956))
        #expect(vm.config.advanced.display.viewMode == .threeD)
    }

    @Test func onlySheetScenesZoomTheWell() {
        for scene in ScreenshotScene.allCases {
            if scene.viewMode == .threeD {
                #expect(scene.wellZoom > 1)
                #expect(scene.sheetScale > 1)
            } else {
                #expect(scene.wellZoom == 1)
                #expect(scene.sheetScale == 1)
            }
        }
    }

    @MainActor
    @Test func sceneWellZoomSurvivesRun() {
        let vm = SimulationViewModel { MockSimulationEngine(bodies: $0.bodies) }
        let scene = ScreenshotScene.probe3D
        vm.run(scene.config, canvasSize: CGSize(width: 440, height: 956))
        vm.wellCamera.setZoom(scene.wellZoom)
        #expect(vm.wellCamera.zoom == scene.wellZoom)
    }

    @Test func onlyTheInfoSceneFixesTheSheetHeight() throws {
        for scene in ScreenshotScene.allCases {
            if scene.opensInfoSheet {
                let fraction = try #require(scene.infoSheetFraction)
                // Low enough to leave the scene's subject (mid-screen) visible.
                #expect((0.2...0.5).contains(fraction))
            } else {
                #expect(scene.infoSheetFraction == nil)
            }
        }
    }

    @Test func infoSheetHidesAdvertOnlyForScreenshotScenes() {
        #expect(ScreenshotScene.showsAdvert(scene: nil))
        for scene in ScreenshotScene.allCases {
            #expect(!ScreenshotScene.showsAdvert(scene: scene))
        }
    }
}
#endif
