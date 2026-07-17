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

/// Handle all matrix mathematics.
///
public struct Matrix<let N: Int, let M: Int> {
    var data: InlineArray<N, InlineArray<M, Double>>

    init(_ matrix: InlineArray<N, InlineArray<M, Double>>) {
        data = matrix
    }

    static func build(_ element: (_ i: Int, _ j: Int) -> Double) -> Matrix {
        var result = Matrix(InlineArray(repeating: InlineArray(repeating: 0.0)))
        for i: Int in 0..<N {
            for j: Int in 0..<M {
                result.data[i][j] = element(i, j)
            }
        }
        return result
    }

    /// Return a specific element within the matrix
    func entry(_ i: Int, _ j: Int) -> Double {
        data[i][j]
    }

    /// Perform a row-major order transposition
    func transpose() -> Matrix<M, N> {
        .build { i, j in data[j][i] }
    }

    /// Add the values of two matricies together.
    static func + (left: Matrix, right: Matrix) -> Matrix {
        .build { i, j in left.data[i][j] + right.data[i][j] }
    }

    /// Subtract the values of two matricies together.
    static func - (left: Matrix, right: Matrix) -> Matrix {
        .build { i, j in left.data[i][j] - right.data[i][j] }
    }

}

/// Multiply two matricies together.
/// - Returns: a Matrix product
public func * <let N: Int, let K: Int, let M: Int>(left: Matrix<N, K>, right: Matrix<K, M>) -> Matrix<N, M> {
    .build { i, j in
        var sum = 0.0
        for k in 0..<K {
            sum += left.data[i][k] * right.data[k][j]
        }
        return sum
    }
}

/// Perform equality checking by doing it manually because ``InlineArray`` does
/// not conform to ``Equatable``.
extension Matrix: Equatable {
    public static func == (left: Matrix, right: Matrix) -> Bool {
        for i in 0..<N {
            for j in 0..<M where left.data[i][j] != right.data[i][j] {
                return false
            }
        }
        return true
    }
}

// MARK: - Vector
public typealias Vector<let N: Int> = Matrix<N, 1>

extension Matrix where M == 1 {
    init(_ elements: InlineArray<N, Double>) {
        self.init(InlineArray(repeating: InlineArray(repeating: 0.0)))
        for i in 0..<N {
            data[i][0] = elements[i]
        }
    }

    /// Return a specific element from the vector
    public func entry(_ i: Int) -> Double {
        data[i][0]
    }
}

extension Matrix where N == 2, M == 2 {

    /// Calculate the determinant of the matrix.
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

extension Matrix where N == M {
    static var unit: Matrix {
        .build { i, j in i == j ? 1 : 0 }
    }
}
