import Testing

@testable import Sync

@Test func testSelectWeighing() {
    let candidates = [
        Snapshot(index: 0, offset: 0.0, offsetUncertainty: 0.01, delay: 0.09, leapIndicator: .normal),
        Snapshot(index: 0, offset: 0.0, offsetUncertainty: 0.09, delay: 0.01, leapIndicator: .normal),
        Snapshot(index: 0, offset: 0.05, offsetUncertainty: 0.01, delay: 0.09, leapIndicator: .normal),
        Snapshot(index: 0, offset: 0.05, offsetUncertainty: 0.09, delay: 0.01, leapIndicator: .normal),
    ]
    let config = SelectConfig(rangeStatisticalWeight: 1.0, rangeDelay: 0.0, maxUncertainty: 1.0, minSources: 4)
    #expect(SourceSelector.select(candidates, config: config).count == 0)

    let reducedConfig = SelectConfig(rangeStatisticalWeight: 1.0, rangeDelay: 0.0, maxUncertainty: 1.0, minSources: 3)
    #expect(SourceSelector.select(candidates, config: reducedConfig).count == 0)

    let wideConfig = SelectConfig(rangeStatisticalWeight: 1.0, rangeDelay: 1.0, maxUncertainty: 1.0, minSources: 3)
    #expect(SourceSelector.select(candidates, config: wideConfig).count == 4)
}
