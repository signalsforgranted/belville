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

/// Handle all Matrix mathematics.
struct Matrix<let N: Int, let M: Int> {
    var data: InlineArray<N, InlineArray<M, Double>>

    init(_ rows: InlineArray<N, InlineArray<M, Double>>) {
        data = rows
    }

    static func build(_ element: (_ i: Int, _ j: Int) -> Double) -> Matrix {
        var result = Matrix(InlineArray(repeating: InlineArray(repeating: 0)))
        for i in 0..<N {
            for j in 0..<M {
                result.data[i][j] = element(i, j)
            }
        }
        return result
    }

    func entry(_ i: Int, _ j: Int) -> Double {
        data[i][j]
    }

    func transpose() -> Matrix<M, N> {
        .build { i, j in data[j][i] }
    }

    static func + (left: Matrix, right: Matrix) -> Matrix {
        .build { i, j in left.data[i][j] + right.data[i][j] }
    }

    static func - (left: Matrix, right: Matrix) -> Matrix {
        .build { i, j in left.data[i][j] - right.data[i][j] }
    }

    static func * (left: Double, right: Matrix) -> Matrix {
        .build { i, j in left * right.data[i][j] }
    }
}

func * <let N: Int, let K: Int, let M: Int>(
    left: Matrix<N, K>,
    right: Matrix<K, M>
) -> Matrix<N, M> {
    .build { i, j in
        var sum = 0.0
        for k in 0..<K {
            sum += left.data[i][k] * right.data[k][j]
        }
        return sum
    }
}

extension Matrix: Equatable {
    /// Perform equality checks, as ``InlineArray`` which does not conform to ``Equatable``.
    static func == (left: Matrix, right: Matrix) -> Bool {
        for i in 0..<N {
            for j in 0..<M where left.data[i][j] != right.data[i][j] {
                return false
            }
        }
        return true
    }
}

// MARK: - Vectors

typealias Vector<let N: Int> = Matrix<N, 1>

extension Matrix where M == 1 {
    init(_ elements: InlineArray<N, Double>) {
        self.init(InlineArray(repeating: InlineArray(repeating: 0)))
        for i in 0..<N {
            data[i][0] = elements[i]
        }
    }

    func entry(_ i: Int) -> Double {
        data[i][0]
    }

    func inner(_ right: Vector<N>) -> Double {
        var sum = 0.0
        for i in 0..<N {
            sum += data[i][0] * right.data[i][0]
        }
        return sum
    }
}

// MARK: - Square matrices

extension Matrix where N == M {
    static var unit: Matrix {
        .build { i, j in i == j ? 1 : 0 }
    }

    func symmetrize() -> Matrix {
        .build { i, j in (data[i][j] + data[j][i]) / 2 }
    }
}

// MARK: - Inverses, specialized like Rust's `impl Matrix<1, 1>` / `impl Matrix<2, 2>`

extension Matrix where N == 1, M == 1 {
    func determinant() -> Double {
        data[0][0]
    }

    func inverse() -> Matrix {
        Matrix([[1 / data[0][0]]])
    }
}

extension Matrix where N == 2, M == 2 {
    func determinant() -> Double {
        data[0][0] * data[1][1] - data[0][1] * data[1][0]
    }

    func inverse() -> Matrix {
        let d = 1 / determinant()
        return Matrix([
            [d * data[1][1], -d * data[0][1]],
            [-d * data[1][0], d * data[0][0]],
        ])
    }
}
