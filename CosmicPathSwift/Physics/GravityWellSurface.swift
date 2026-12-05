//
//  GravityWellSurface.swift
//  CosmicPathSwift
//
//  Depth of the gravity-well sheet (issue #38): spacetime drawn as a rubber
//  sheet pulled down under each body. Purely illustrative, like the 2D grid
//  warp: a picture of the potential, not a true embedding of spacetime.
//
//  Two profiles:
//  - `newtonian` (Visual, planetary Realistic, 3-body): softened point-mass
//    wells, weighted by log(mass) so a light body's well stays visible next
//    to a heavy one, then soft-capped with tanh so the deepest well has no
//    flat bottom.
//  - `flamm` (strong field): Flamm's paraboloid z = 2√(rₛ(r − rₛ)) around
//    the black hole, the same geometry as `SchwarzschildGridWarp`. Far from
//    the hole (Planet, S2: thousands of rₛ) the true funnel is too shallow
//    to see, so it is deepened, keeping its shape, and the orbiter gets a
//    dimple of its own (issue #40).
//
//  Depth is in simulation length units and positive downward (into the well).
//  Bodies are flattened onto the orbital plane: only x and y are used.
//

import Foundation

// MARK: - WellSource

/// One body pulling the sheet down, flattened onto the orbital plane.
struct WellSource: Equatable, Sendable {
    let x: Double
    let y: Double
    let mass: Double
    /// Narrowest this body's well may be: 2 rₛ for Visual Black Hole Mode's
    /// hole, whose drawn disc would otherwise hide a narrower funnel.
    var minimumWidth: Double = 0
}

// MARK: - FlammDimple

/// The orbiter's own Newtonian well on a Flamm sheet: a minimum-weight body's
/// softened, soft-capped well (the planet in Planet, S2 in S2).
struct FlammDimple: Equatable, Sendable {
    let width: Double
    let depthScale: Double
    let cap: Double
}

// MARK: - GravityWellProfile

/// The shape of the wells.
enum GravityWellProfile: Equatable, Sendable {
    /// Softened, log-weighted, soft-capped Newtonian wells.
    /// - wellWidth: softening ε of each well's 1/√(r² + ε²) profile (a source's
    ///   `minimumWidth` can widen its own well).
    /// - depthScale: depth of a weight-1 well's bottom before the cap.
    /// - cap: depth the tanh soft cap approaches but never reaches.
    case newtonian(wellWidth: Double, depthScale: Double, cap: Double)
    /// Flamm's paraboloid around the first source, flat from `rimRadius` out.
    /// - exaggeration: depth multiplier, 1 at true scale; deepens a funnel too
    ///   shallow to see without changing its shape.
    /// - dimple: the other sources' own wells, or nil (the Probe is a point mass).
    case flamm(schwarzschildRadius: Double, rimRadius: Double, exaggeration: Double = 1, dimple: FlammDimple? = nil)
}

// MARK: - GravityWellSurface

/// Depth of the sheet at any point of the orbital plane.
struct GravityWellSurface: Equatable, Sendable {
    let sources: [WellSource]
    let profile: GravityWellProfile
    /// Depth exaggeration (the Grid Warp setting): 0 flat, 1 default.
    let strength: Double

    /// Log weight of each source, index-aligned with `sources`.
    private let weights: [Double]

    /// Lightest weight a body with mass gets, so tiny planets still dent the sheet.
    static let minimumWeight = 0.15
    /// Well width as a fraction of the view extent (the softening is usually far smaller).
    static let wellWidthFraction = 0.12
    /// Depth of a weight-1 well before the cap, as a fraction of the view extent.
    static let depthFraction = 1.0
    /// Soft-cap depth as a fraction of the view extent.
    static let capFraction = 1.4
    /// Radius where the Flamm funnel meets the flat sheet, as a fraction of the view extent.
    static let rimFraction = 1.6
    /// Shallowest a Flamm funnel may look: its depth as a fraction of the view
    /// extent. Shallower true-scale funnels are deepened to it (the Probe's,
    /// about 0.8, is left alone).
    static let minimumFlammDepthFraction = 0.5

    init(sources: [WellSource], profile: GravityWellProfile, strength: Double) {
        self.sources = sources
        self.profile = profile
        self.strength = strength
        self.weights = Self.logWeights(masses: sources.map(\.mass))
    }

    // MARK: Depth

    /// Depth of the sheet at (x, y), positive downward.
    func depth(x: Double, y: Double) -> Double {
        guard strength > 0, !sources.isEmpty else { return 0 }
        switch profile {
        case let .newtonian(wellWidth, depthScale, cap):
            return newtonianDepth(x: x, y: y, wellWidth: wellWidth, depthScale: depthScale, cap: cap)
        case let .flamm(rs, rim, exaggeration, dimple):
            let hole = sources[0]
            let funnel = strength * exaggeration * Self.flammDepth(r: hypot(x - hole.x, y - hole.y), rs: rs, rim: rim)
            return funnel + (dimple.map { dimpleDepth(x: x, y: y, dimple: $0) } ?? 0)
        }
    }

    /// Depth of the Flamm funnel at the bottom of its throat; nil for Newtonian wells.
    var horizonDepth: Double? {
        guard case let .flamm(rs, rim, exaggeration, _) = profile else { return nil }
        return strength * exaggeration * Self.flammDepth(r: 0, rs: rs, rim: rim)
    }

    /// How much a Flamm funnel is deepened beyond true scale; 1 otherwise.
    var exaggeration: Double {
        guard case let .flamm(_, _, exaggeration, _) = profile else { return 1 }
        return exaggeration
    }

    /// Width ε of source `index`'s well: the profile's width, or the source's minimum if wider.
    func wellWidth(of index: Int) -> Double {
        guard case let .newtonian(width, _, _) = profile else { return 0 }
        return max(width, sources[index].minimumWidth)
    }

    /// Log weight of source `index`: 1 for the heaviest, at least `minimumWeight`
    /// for any body with mass, 0 for a massless one.
    func weight(of index: Int) -> Double {
        weights[index]
    }

    /// Σ wᵢ · ε/√(r² + ε²), scaled, then soft-capped: cap · tanh(d / cap).
    private func newtonianDepth(x: Double, y: Double, wellWidth: Double, depthScale: Double, cap: Double) -> Double {
        guard wellWidth > 0, cap > 0 else { return 0 }
        var raw = 0.0
        for (source, weight) in zip(sources, weights) where weight > 0 {
            let r = hypot(x - source.x, y - source.y)
            let width = max(wellWidth, source.minimumWidth)
            raw += weight * width / (r * r + width * width).squareRoot()
        }
        return cap * tanh(strength * depthScale * raw / cap)
    }

    /// The orbiters' minimum-weight wells on a Flamm sheet (every source but the hole).
    private func dimpleDepth(x: Double, y: Double, dimple: FlammDimple) -> Double {
        guard dimple.width > 0, dimple.cap > 0 else { return 0 }
        let raw = sources.dropFirst().reduce(0.0) { sum, source in
            let r = hypot(x - source.x, y - source.y)
            return sum + Self.minimumWeight * dimple.width / (r * r + dimple.width * dimple.width).squareRoot()
        }
        return dimple.cap * tanh(strength * dimple.depthScale * raw / dimple.cap)
    }

    /// z(rim) − z(r) with z = 2√(rₛ(r − rₛ)); deepest inside the horizon, 0 past the rim.
    private static func flammDepth(r: Double, rs: Double, rim: Double) -> Double {
        guard rs > 0, rim > rs else { return 0 }
        let height = { (radius: Double) in 2 * (rs * (radius - rs)).squareRoot() }
        let clamped = min(max(r, rs), rim)
        return height(rim) - height(clamped)
    }

    /// log1p(m / m_min) / log1p(m_max / m_min), floored at `minimumWeight`.
    private static func logWeights(masses: [Double]) -> [Double] {
        let positive = masses.filter { $0 > 0 }
        guard let lightest = positive.min(), let heaviest = positive.max() else {
            return masses.map { _ in 0 }
        }
        guard heaviest > lightest else { return masses.map { $0 > 0 ? 1 : 0 } }
        let range = log1p(heaviest / lightest)
        return masses.map { mass in
            guard mass > 0 else { return 0 }
            return max(minimumWeight, log1p(mass / lightest) / range)
        }
    }
}

// MARK: - Factory

extension GravityWellSurface {

    /// The sheet for `bodies` under `config`, sized to the current view extent.
    ///
    /// Strong field (Realistic 2-body Black Hole Mode) gets Flamm's paraboloid
    /// around body 0; everything else gets Newtonian wells whose width is at
    /// least `wellWidthFraction` of the view, so they read as funnels, not needles.
    static func make(
        bodies: [CelestialBody], config: SimulationConfig, viewExtent: Double, strength: Double
    ) -> GravityWellSurface {
        // Visual Black Hole Mode draws the hole as a disc rₛ wide (2-body only).
        let holeWidth = config.isBlackHoleMode && config.mode == .twoBody && !config.isStrongField
            ? 2 * config.scale.constants.schwarzschildRadius(mass: bodies.first?.mass ?? 0) : 0
        let sources = bodies.enumerated().map { index, body in
            WellSource(x: body.position.x, y: body.position.y, mass: body.mass,
                       minimumWidth: index == 0 ? holeWidth : 0)
        }
        return GravityWellSurface(
            sources: sources,
            profile: profile(bodies: bodies, config: config, viewExtent: viewExtent),
            strength: strength
        )
    }

    private static func profile(
        bodies: [CelestialBody], config: SimulationConfig, viewExtent: Double
    ) -> GravityWellProfile {
        if config.isStrongField, let hole = bodies.first {
            let rs = config.scale.constants.schwarzschildRadius(mass: hole.mass)
            return .flamm(
                schwarzschildRadius: rs, rimRadius: flammRim(rs: rs, viewExtent: viewExtent),
                exaggeration: flammExaggeration(rs: rs, viewExtent: viewExtent),
                dimple: config.isBlackHolePlanet || config.isGalacticCenter ? FlammDimple(
                    width: wellWidthFraction * viewExtent,
                    depthScale: depthFraction * viewExtent,
                    cap: capFraction * viewExtent
                ) : nil
            )
        }
        let softening = InitialConditions.softening(config: config)
        return .newtonian(
            wellWidth: max(softening, wellWidthFraction * viewExtent),
            depthScale: depthFraction * viewExtent,
            cap: capFraction * viewExtent
        )
    }

    /// Below this exaggeration the sheet counts as true scale and gets no label.
    static let exaggerationLabelThreshold = 1.05

    /// "×2.5" or "×36" for an exaggerated funnel; nil when it is (about) true scale.
    static func exaggerationLabel(_ exaggeration: Double) -> String? {
        guard exaggeration >= exaggerationLabelThreshold else { return nil }
        if exaggeration < 10 { return "×" + String(format: "%.1f", exaggeration) }
        return "×" + SimulationConfig.groupedInteger(exaggeration)
    }

    /// Where the Flamm funnel meets the flat sheet.
    private static func flammRim(rs: Double, viewExtent: Double) -> Double {
        max(rimFraction * viewExtent, 2 * rs)
    }

    /// Multiplier that brings a true-scale funnel's depth up to
    /// `minimumFlammDepthFraction` of the view; 1 if it is already that deep.
    /// The true depth, 2√(rₛ·rim), shrinks relative to the view as √(rₛ/extent).
    /// The 2D grid's `SchwarzschildGridWarp` uses the same factor.
    static func flammExaggeration(rs: Double, viewExtent: Double) -> Double {
        let trueDepth = flammDepth(r: 0, rs: rs, rim: flammRim(rs: rs, viewExtent: viewExtent))
        guard trueDepth > 0, viewExtent > 0 else { return 1 }
        return max(1, minimumFlammDepthFraction * viewExtent / trueDepth)
    }
}
