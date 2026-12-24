import SwiftUI

/// A playlist's sections: a header and everything under it, up to the next header.
extension Playlist {
    /// The rows of the section whose header is at `index`, the header included.
    func section(at index: Int) -> Range<Int> {
        let end = items[(index + 1)...].firstIndex { $0.isHeader } ?? items.count
        return index..<end
    }

    /// Moves dragged rows. A header takes its whole section with it, and the section lands between other
    /// sections: dropped inside one, it goes past it in the direction of the drag, so no section is split.
    /// A header with nothing under it goes exactly where it is dropped, which is how a new header is put
    /// above the items it is for.
    mutating func moveItems(from: IndexSet, to: Int) {
        guard from.count == 1, let header = from.first, items.indices.contains(header), items[header].isHeader,
              case let rows = section(at: header), rows.count > 1 else {
            items.move(fromOffsets: from, toOffset: to)
            return
        }
        guard to < rows.lowerBound || to > rows.upperBound else { return }   // dropped on its own section
        var target = to
        if to < rows.lowerBound {
            while target > 0, !items[target].isHeader { target -= 1 }
        } else {
            while target < items.count, !items[target].isHeader { target += 1 }
        }
        items.move(fromOffsets: IndexSet(integersIn: rows), toOffset: target)
    }
}
