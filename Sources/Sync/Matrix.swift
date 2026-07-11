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

}

public func * <let N: Int, let K: Int, let M: Int>(left: Matrix<N, K>, right: Matrix<K, M>) -> Matrix<N, M> {
    .build { i, j in
        var sum = 0.0
        for k in 0..<K {
            sum += left.data[i][k] * right.data[k][j]
        }
        return sum
    }
}

extension Matrix: Equatable {
    public static func == (left: Matrix, right: Matrix) -> Bool {
        // Because `InlineArray` doesn't conform to Equatable
        for i in 0..<N {
            for j in 0..<M where left.data[i][j] != right.data[i][j] {
                return false
            }
        }
        return true
    }
}
