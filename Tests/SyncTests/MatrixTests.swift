import Testing

@testable import Sync

@Test func matrixMultiply() throws {
    let a = Matrix([[1.0, 2.0], [3.0, 4.0]])
    let b = Matrix([[5.0, 6.0], [7.0, 8.0]])
    #expect(a * b == Matrix([[19.0, 22.0], [43.0, 50.0]]))
}
