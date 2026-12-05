//
//  SimulationViewModel+GravityWell.swift
//  CosmicPathSwift
//
//  Camera control for the gravity-well sheet (issue #38).
//

import Foundation

extension SimulationViewModel {

    /// How much a far-away Realistic black hole's curvature is exaggerated
    /// (issue #40): the sheet's depth and the 2D grid's squeeze. 1 at true
    /// scale and outside strong field.
    var flammExaggeration: Double {
        guard config.isStrongField, let holeMass = bodyMasses.first else { return 1 }
        let rs = config.scale.constants.schwarzschildRadius(mass: holeMass)
        return GravityWellSurface.flammExaggeration(rs: rs, viewExtent: viewExtent)
    }

    /// Elevation of the sheet's camera, within `WellCamera.elevationRange`.
    var wellCameraElevation: Double { wellCamera.elevation }

    /// Rotates the sheet's camera by drag deltas. The azimuth is shared with the
    /// orbit view, so both panels of Split turn together; the elevation is the
    /// sheet's own and stays inside `WellCamera.elevationRange`.
    func rotateWellCamera(deltaAzimuth: Double, deltaElevation: Double) {
        wellCamera.elevation = WellCamera.clamped(wellCamera.elevation + deltaElevation)
        rotateCamera(deltaAzimuth: deltaAzimuth, deltaElevation: 0)
    }
}
