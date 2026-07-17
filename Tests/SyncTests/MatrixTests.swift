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

import Testing

@testable import Sync

@Test func matrixEntry() {
    let matrix = Matrix([[1.0, 2.0], [3.0, 4.0]])
    #expect(matrix.entry(0, 1) == 2.0)
}

@Test func matrixTranspose() {
    let a = Matrix([[1, 1], [0, 1]])
    let b = Matrix([[1, 0], [1, 1]])
    #expect(a.transpose() == b)
    #expect(b.transpose() == a)
}

@Test func matrixMultiply() {
    let a = Matrix([[1.0, 2.0], [3.0, 4.0]])
    let b = Matrix([[5.0, 6.0], [7.0, 8.0]])
    #expect(a * b == Matrix([[19.0, 22.0], [43.0, 50.0]]))
}

@Test func matrixAdd() {
    let a = Matrix([[1, 0], [0, 1]])
    let b = Matrix([[0, -1], [-1, 0]])
    #expect(a + b == Matrix([[1, -1], [-1, 1]]))
}

@Test func matrixSubtract() {
    let a = Matrix([[1, 0], [0, 1]])
    let b = Matrix([[0, 1], [1, 0]])
    #expect(a - b == Matrix([[1, -1], [-1, 1]]))
}

@Test func vectorAdd() {
    let a = Vector<2>([1, 0])
    let b = Vector<2>([0, -1])
    #expect(a + b == Vector<2>([1, -1]))
}

@Test func vectorSubtract() {
    let a = Vector<2>([1, 0])
    let b = Vector<2>([0, 1])
    #expect(a - b == Vector<2>([1, -1]))
}

@Test func vectorEntry() {
    let a = Vector([1, 0, 3, 2])
    #expect(a.entry(2) == 3)
}

@Test func matrixDeterminant() {
    let a = Matrix([[1, 2], [2, 1]])
    let b: Double = -3.0
    #expect(a.determinant() == b)
}

@Test func matrixInverse() {
    let a = Matrix([[1, 1], [1, 2]])
    let b = a.inverse()
    #expect(a * b == Matrix<2, 2>.unit)
}
