//============================================================================//
// This source file is part of the Belville project.
//
// Copyright 2025- the Belville authors.
// Licensed under Apache License v2.0.
//
// See LICENSE.txt for license information.
//
// SPDX-License-Identifier: Apache-2.0
//============================================================================//

import NTP
import Synchronization

/// Square two numbers together. This wrapper function is just to make the intent in context a little more clearer.
func sqr(_ x: Double) -> Double { x * x }

/// A unique identifier for each source, which may be removed and then re-spawned on the same address,
struct ClockId: Hashable {
    let rawValue: UInt64

    init(_ rawValue: UInt64) {
        self.rawValue = rawValue
    }

    /// In the contexts of sending or receiving, "system" is us!
    static let system: ClockId = ClockId(0)

    private static let counter: Atomic<UInt64> = Atomic<UInt64>(1)

    /// Increment the clock identifier - as this is an ``Atomic`` type under the
    /// hood, there is a guarantee that this number will be unique to this
    /// process. Given a space of 2^64-1, the chance of potential collision are
    /// low enough to not be a concern here.
    static func next() -> ClockId {
        ClockId(counter.wrappingAdd(1, ordering: .relaxed).oldValue)
    }
}

struct KalmanState: Equatable {
    var state: Vector<2>
    var uncertainty: Matrix<2, 2>
    var time: Timestamp64

    init(state: Vector<2>, uncertainty: Matrix<2, 2>, time: Timestamp64) {
        self.state = state
        self.uncertainty = uncertainty
        self.time = time
    }

    func correctPeriodicity(_ period: Double?) -> KalmanState {
        guard let period else { return self }
        var result = self
        while result.state.entry(0, 0) > period / 2.0 {
            result.state = result.state - Vector<2>([period, 0.0])
        }
        while result.state.entry(0, 0) < -period / 2.0 {
            result.state = result.state + Vector<2>([period, 0.0])
        }
        return result
    }

    func progressTime(to time: Timestamp64, wander: Double, period: Double?) -> KalmanState {
        if time > self.time {
            return self
        }

        let deltaT = Double((time - self.time).ntpSeconds())
        let update = Matrix([[1.0, deltaT], [0.0, 1.0]])
        let processNoise = Matrix([
            [wander * deltaT * deltaT * deltaT / 3.0, wander * deltaT * deltaT / 2.0],
            [wander * deltaT * deltaT / 2.0, wander * deltaT],
        ])
        return KalmanState(
            state: update * state,
            uncertainty: update * uncertainty * update.transpose() + processNoise,
            time: time
        )
    }

    /// Inflate the offset uncertainty to account for a server's advertised root dispersion.
    func addServerDispersion(_ dispersion: Double) -> KalmanState {
        KalmanState(
            state: state,
            uncertainty: uncertainty + Matrix([[dispersion * dispersion, 0.0], [0, 0]]),
            time: time
        )
    }

    // These values are all computed and used throughout other components.

    public var offset: Double { state.entry(0) }
    public var offsetVariance: Double { uncertainty.entry(0, 0) }

    func merging(with other: KalmanState) -> KalmanState {
        // TODO check time == other.time, throw exception

        let mixer: Matrix<2, 2> = (uncertainty + other.uncertainty).inverse()
        return KalmanState(
            state: state + uncertainty * mixer * (other.state - state),
            uncertainty: uncertainty * mixer * other.uncertainty,
            time: time
        )
    }

}

public struct MeasurementStats {
    var observeProbability: Double
    var weight: Double
}
