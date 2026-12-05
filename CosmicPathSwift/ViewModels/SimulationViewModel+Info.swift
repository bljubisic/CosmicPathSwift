//
//  SimulationViewModel+Info.swift
//  CosmicPathSwift
//
//  The snapshot the "What am I looking at?" sheet is built from (issue #34).
//

import Foundation

extension SimulationViewModel {

    /// Everything the "What am I looking at?" sheet explains (issue #34).
    var infoSnapshot: InfoSnapshot {
        InfoSnapshot(
            config: config,
            metrics: metrics,
            systemMetrics: systemMetrics,
            bodyLabels: bodyLabels,
            coordinateScale: coordinateScale,
            habitableZone: habitableZone,
            habitableStatus: habitableStatus,
            planetEquilibriumTemperature: planetEquilibriumTemperature,
            isHabitableZoneOffScreen: isHabitableZoneOffScreen,
            activeRealTimeRate: activeRealTimeRate,
            wellExaggeration: gravityWellScene?.surface.exaggeration ?? 1
        )
    }
}
