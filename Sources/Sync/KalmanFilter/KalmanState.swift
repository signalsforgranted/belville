//────────────────────────────────────────────────────────────────────────────────────────────────//
//  ┌────────────────┐
//  │   11  12  1    │  This source file is part of the Belville Project.
//  │  10    |    2  │  Copyright 2025- the Belville authors.
//  │  9     @ -- 3  │
//  │   8        4   │  Licensed under Apache License v2.0.
//  │    7  6  5     │
//  └────────────────┘
// SPDX-License-Identifier: Apache-2.0
//────────────────────────────────────────────────────────────────────────────────────────────────//

import NTP
import Synchronization

/// Required for `exp()`, and to avoid Foundation.
#if os(macOS)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#else
#error("Unsupported platform!")
#endif

/// Square two numbers together. This wrapper function is just to make the intent in context a
/// little clearer.
func sqr(_ x: Double) -> Double { x * x }

/// Approximation of 1 minus the chi-squared cumulative distribution function (CDF),
/// with 1 degree of freedom.
///
/// - SeeAlso:
///     - [Wikipedia: Error function](https://en.wikipedia.org/wiki/Error_function)
func chi1(_ chi: Double) -> Double {
    let p = 0.3275911
    let a1 = 0.254829592
    let a2 = -0.284496736
    let a3 = 1.421413741
    let a4 = -1.453152027
    let a5 = 1.061405429

    let x = (chi / 2).squareRoot()
    let t = 1 / (1 + p * x)
    return (a1 * t + a2 * t * t + a3 * t * t * t + a4 * t * t * t * t + a5 * t * t * t * t * t)
        * exp(-(x * x))
}

struct MeasurementStats {
    var observeProbability: Double
    var weight: Double
}

/// A unique identifier for each source, which may be removed and then re-spawned on the same address.
public struct ClockId: Hashable, Sendable {
    let rawValue: UInt64

    init(_ rawValue: UInt64) {
        self.rawValue = rawValue
    }

    /// When sending or receiving, `system` identifies this process's own clock.
    static let system: ClockId = ClockId(0)

    private static let counter: Atomic<UInt64> = Atomic<UInt64>(1)

    /// Increment the clock identifier - as this is an ``Atomic`` type under the hood, there is a
    /// guarantee that this number will be unique to this process. Given a space of 2^64-1, the
    /// chance of potential collision are low enough to not be a concern here.
    package static func next() -> ClockId {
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
        if time - self.time < .zero {
            return self
        }

        let deltaT = Double((time - self.time).toSeconds())
        let update = Matrix([[1.0, deltaT], [0.0, 1.0]])
        let processNoise = Matrix([
            [wander * deltaT * deltaT * deltaT / 3.0, wander * deltaT * deltaT / 2.0],
            [wander * deltaT * deltaT / 2.0, wander * deltaT],
        ])
        return KalmanState(
            state: update * state,
            uncertainty: update * uncertainty * update.transpose() + processNoise,
            time: time
        ).correctPeriodicity(period)
    }

    /// Inflate the offset uncertainty to account for a server's advertised root dispersion.
    func addServerDispersion(_ dispersion: Double) -> KalmanState {
        KalmanState(
            state: state,
            uncertainty: uncertainty + Matrix([[dispersion * dispersion, 0.0], [0, 0]]),
            time: time
        )
    }

    public func absorbing(
        measurement: Matrix<1, 2>,
        value: Vector<1>,
        noise: Matrix<1, 1>,
        period: Double?,
        periodCorrection: (Vector<1>, Vector<1>, Double?) -> Vector<1>
    ) -> (KalmanState, MeasurementStats) {
        let prediction = measurement * state
        let correctedValue = periodCorrection(value, prediction, period)
        let difference = correctedValue - prediction
        let differenceCovariance = (measurement * uncertainty) * measurement.transpose() + noise
        let differenceCovarianceInverse = differenceCovariance.inverse()
        let updateStrength = (uncertainty * measurement.transpose()) * differenceCovarianceInverse

        let observeProbability = chi1(difference.inner(differenceCovarianceInverse * difference))
        // 1 - x here because the weight should shrink as measurement noise
        // dominates the innovation covariance.
        let weight = 1.0 - noise.determinant() / differenceCovariance.determinant()

        let updated = KalmanState(
            state: state + updateStrength * difference,
            uncertainty: ((Matrix<2, 2>.unit - updateStrength * measurement) * uncertainty).symmetrize(),
            time: time
        ).correctPeriodicity(period)

        return (updated, MeasurementStats(observeProbability: observeProbability, weight: weight))
    }

    func merging(with other: KalmanState) -> KalmanState {
        assert(time == other.time, "Can't merge filter states where time differs!")
        let mixer: Matrix<2, 2> = (uncertainty + other.uncertainty).inverse()
        return KalmanState(
            state: state + uncertainty * mixer * (other.state - state),
            uncertainty: uncertainty * mixer * other.uncertainty,
            time: time
        )
    }

    /// Apply frequency correction
    func processFrequencySteering(
        to time: Timestamp64,
        steer: Double,
        wander: Double,
        period: Double?
    ) -> KalmanState {
        var result = progressTime(to: time, wander: wander, period: period)
        result.state = result.state - Vector([0.0, steer])
        return result
    }

    /// Applies an instantaneous offset step (e.g. after the clock itself
    /// was stepped by `steer` seconds).
    public func processOffsetSteering(_ steer: Double, period: Double?) -> KalmanState {
        KalmanState(
            state: state - Vector<2>([steer, 0.0]),
            uncertainty: uncertainty,
            time: time + NTPDuration(seconds: steer)
        ).correctPeriodicity(period)
    }

    // These values are all computed and used throughout other components.
    public var offset: Double { state.entry(0) }
    public var offsetVariance: Double { uncertainty.entry(0, 0) }
    public var frequency: Double { state.entry(1) }
    public var frequencyVariance: Double { uncertainty.entry(1, 1) }

}
