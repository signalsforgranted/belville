/// Handle all matrix mathematics.
///
struct Matrix {
    let rows: Int
    let cols: Int
    private var data: [[Double]]

    init(_ matrix: [[Double]]) {
        precondition(
            !matrix.isEmpty && matrix.allSatisfy { $0.count == matrix[0].count },
            "Matrix must not be empty and have equal rows to columns"
        )
        self.rows = matrix.count
        self.cols = matrix[0].count
        self.data = matrix
    }

    static func == (left: Matrix, right: Matrix) -> Bool {
        left.rows == right.rows && left.cols == right.cols && left.data == right.data
    }

    /// Multiply two matrices together
    ///
    static func * (left: Matrix, right: Matrix) -> Matrix {
        precondition(left.rows == right.cols, "Both dimensions must match")
        var result: [[Double]] = Array(repeating: Array(repeating: 0, count: right.cols), count: left.rows)
        for i: Int in 0..<left.rows {
            for k: Int in 0..<left.cols {
                let sum: Double = left.data[i][k]
                guard sum != 0 else { continue }
                for j: Int in 0..<right.cols {
                    result[i][j] += sum * right.data[k][j]
                }
            }
        }
        return Matrix(result)
    }

}
