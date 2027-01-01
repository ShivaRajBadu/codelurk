/// Places the cells of an HTML table. They can take several rows and columns, and the tags that end them are often left out.
public struct TableGrid: Equatable {
    public struct Cell: Equatable {
        public let row: Int, column: Int
        public var rows = 1, columns = 1
        public init(row: Int, column: Int, rows: Int = 1, columns: Int = 1) { self.row = row; self.column = column; self.rows = rows; self.columns = columns }
    }
    /// How many there are so far. A row without cells doesn't count.
    public private(set) var rows = 0, columns = 0
    /// The cell that is being written.
    public private(set) var cell: Cell?
    private var last: Cell?
    private let most: Int
    /// The last row that each column is taken in, by a cell that began above.
    private var taken: [Int] = []
    private var next = 0, isRowOpen = false

    public init(most: Int) { self.most = most }

    /// Starts a cell in the next free place of its row. If there is none any more, it goes on with the last one and returns nil.
    public mutating func open(columns wide: Int = 1, rows high: Int = 1) -> Cell? {
        if !isRowOpen { isRowOpen = true; rows += 1; next = 0 }
        let row = rows - 1
        while next < taken.count, taken[next] >= row { next += 1 }
        guard next < most else { cell = last; return nil }
        var width = 1
        while width < wide, next + width < most, next + width >= taken.count || taken[next + width] < row { width += 1 }
        let new = Cell(row: row, column: next, rows: max(1, min(high, 1000)), columns: width)
        while taken.count < next + width { taken.append(-1) }
        for c in next..<(next + width) { taken[c] = row + new.rows - 1 }
        next += width
        columns = max(columns, next)
        cell = new
        last = new
        return new
    }
    public mutating func close() { cell = nil }
    /// Ends the row, and tells which places in it are still empty, if the table has so many columns.
    public mutating func endRow(of count: Int = 0) -> [Cell] {
        cell = nil
        guard isRowOpen else { return [] }
        isRowOpen = false
        return (min(next, count)..<count).filter { $0 >= taken.count || taken[$0] < rows - 1 }.map { Cell(row: rows - 1, column: $0) }
    }

    /// Reads the tables in some HTML, in the order in which they begin. Afterwards their cells are known, and so how many there are.
    public static func all(in pieces: some Sequence<HTMLPiece>, most: Int) -> [TableGrid] {
        var found: [TableGrid] = [], open: [Int] = []
        for piece in pieces {
            guard let step = Step(piece, in: open.last.map { found[$0] }) else { continue }
            switch step {
            case .table(let endsLast):
                if endsLast { open.removeLast() }
                open.append(found.count)
                found.append(TableGrid(most: most))
            case .cell(let columns, let rows): _ = found[open.last!].open(columns: columns, rows: rows)
            case .endCell: found[open.last!].close()
            case .row, .endRow: _ = found[open.last!].endRow()
            case .endTable: open.removeLast()
            }
        }
        return found
    }

    /// What a part of some HTML means for the table it is in.
    public enum Step: Equatable {
        /// One that begins where only rows can be ends the one before.
        case table(endsLast: Bool)
        case row, cell(columns: Int, rows: Int), endCell, endRow, endTable

        public init?(_ piece: HTMLPiece, in table: TableGrid?) {
            /// Reads what comes before any other sign, as in “100%”.
            func number(_ s: String?) -> Int { Int((s ?? "").trimmed().prefix { $0.isASCII && $0.isNumber }) ?? 1 }
            if case .open("table", _) = piece.kind { self = .table(endsLast: table.map { $0.cell == nil } ?? false); return }
            guard let table else { return nil }
            switch piece.kind {
            case .open(let name, let values):
                switch name {
                case "tr", "thead", "tbody", "tfoot": self = .row
                // None means all the rows that are left.
                case "td", "th": let rows = number(values["rowspan"]); self = .cell(columns: number(values["colspan"]), rows: rows == 0 ? 1000 : rows)
                case "img": if table.needsCell { self = .cell(columns: 1, rows: 1) } else { return nil }
                default: return nil
                }
            case .close(let name):
                switch name {
                case "td", "th": self = .endCell
                case "tr", "thead", "tbody", "tfoot": self = .endRow
                case "table": self = .endTable
                default: return nil
                }
            case .text(let s): if table.needsCell, !s.allSatisfy(\.isWhitespace) { self = .cell(columns: 1, rows: 1) } else { return nil }
            }
        }
    }
    /// Text has to be in a cell. Only above the first row is there a place for it, as for the title of the table.
    private var needsCell: Bool { cell == nil && rows > 0 }
}
