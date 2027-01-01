//
//  GravityWellLayout.swift
//  CosmicPathSwift
//
//  The camera and centring rules of the gravity-well sheet (issue #38), pulled
//  out of `GravityWellView` so the App Store artwork fit (issue #46) can use
//  exactly the layout the view draws, without a renderer.
//

import SwiftUI

enum GravityWellLayout {

    /// Below this share of the panel left free, the content insets are ignored.
    static let minimumFreeFraction: CGFloat = 0.4

    /// Orthographic camera on the CoM-centred scene, zoomed by `zoom`.
    static func transformer(
        scene: GravityWellScene, size: CGSize, azimuth: Double, elevation: Double, zoom: Double
    ) -> CoordinateTransformer {
        CoordinateTransformer(
            canvasSize: size,
            simulationSeparation: scene.viewExtent / zoom,
            azimuth: azimuth,
            elevation: elevation
        )
    }

    /// Vertical offset that centres the sheet and its wells in the part of the
    /// panel `contentInsets` leave free (the wells hang below the plane the
    /// camera is centred on). If the insets leave too little room, the whole
    /// panel is used.
    static func verticalShift(mesh: GravityWellMesh, size: CGSize, contentInsets: EdgeInsets) -> CGFloat {
        guard let bounds = mesh.verticalBounds else { return 0 }
        let free = size.height - contentInsets.top - contentInsets.bottom
        let usesInsets = free >= size.height * minimumFreeFraction
        let center = usesInsets ? contentInsets.top + free / 2 : size.height / 2
        return center - (bounds.lowerBound + bounds.upperBound) / 2
    }
}
