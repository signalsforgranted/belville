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

import Testing

@testable import Sync

struct MatrixTests {
    @Test("2x2 matrix multiplication")
    func matrixMul() {
        let a = Matrix<2, 2>([[1, 2], [3, 4]])
        let b = Matrix<2, 2>([[5, 6], [7, 8]])
        let c = Matrix<2, 2>([[19, 22], [43, 50]])

        #expect(c == a * b)
    }

    @Test("2x2 matrix times vector")
    func matrixVectorMul() {
        let a = Matrix<2, 2>([[1, 2], [3, 4]])
        let b = Vector<2>([5, 6])
        let c = Vector<2>([17, 39])

        #expect(c == a * b)
    }

    @Test("2x2 matrix inverse")
    func matrixInverse() {
        let a = Matrix<2, 2>([[1, 1], [1, 2]])
        let b = a.inverse()

        #expect(a * b == Matrix<2, 2>.unit)
    }

    @Test("2x2 matrix transpose")
    func matrixTranspose() {
        let a = Matrix<2, 2>([[1, 1], [0, 1]])
        let b = Matrix<2, 2>([[1, 0], [1, 1]])

        #expect(a.transpose() == b)
        #expect(b.transpose() == a)
    }

    @Test("2x2 matrix addition")
    func matrixAdd() {
        let a = Matrix<2, 2>([[1, 0], [0, 1]])
        let b = Matrix<2, 2>([[0, -1], [-1, 0]])
        let c = Matrix<2, 2>([[1, -1], [-1, 1]])

        #expect(a + b == c)
    }

    @Test("2x2 matrix subtraction")
    func matrixSub() {
        let a = Matrix<2, 2>([[1, 0], [0, 1]])
        let b = Matrix<2, 2>([[0, 1], [1, 0]])
        let c = Matrix<2, 2>([[1, -1], [-1, 1]])

        #expect(a - b == c)
    }

    @Test("vector addition")
    func vectorAdd() {
        let a = Vector<2>([1, 0])
        let b = Vector<2>([0, -1])
        let c = Vector<2>([1, -1])

        #expect(a + b == c)
    }

    @Test("vector subtraction")
    func vectorSub() {
        let a = Vector<2>([1, 0])
        let b = Vector<2>([0, 1])
        let c = Vector<2>([1, -1])

        #expect(a - b == c)
    }
}
