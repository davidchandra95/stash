import StashEditor
import SwiftUI

/// Uses the same settled copy as the note info pane. Never count words on a keystroke.
struct NoteMetadata: View {
  weak var note: OpenNote?
  var body: some View {
    if let note {
      let saved = note.writingApp?.library.note(note.id)
      let words = note.settledDoc.wordCount
      let minutes = max(1, Int((Double(words) / 225).rounded()))
      let tags = saved?.tags ?? note.settledDoc.tags
      HStack(spacing: 8) {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 4) {
            if let saved { Text("Edited \(saved.updated.ago().lowercasedStart) ·").help(saved.updated.formatted()) }
            count(words)
            if words >= 150 { Text("· \(minutes) min read") }
          }.fixedSize()
          count(words).fixedSize()
        }
        .foregroundStyle(Color.secondaryInk)
        .help("\(note.settledDoc.textContent.utf16.count.formatted()) characters · \(minutes) min read")
        if !tags.isEmpty {
          ScrollView(.horizontal) {
            HStack(spacing: 6) {
              ForEach(tags, id: \.self) { tag in
                Button { self.note?.view.onOpen?(.tag(tag), false) } label: {
                  Text("#" + tag).fontWeight(.medium).foregroundStyle(Color(nsColor: Theme.tag(tag)))
                    .padding(.horizontal, 8).frame(height: 23)
                    .background(Color(nsColor: Theme.tagFill(tag)), in: .capsule)
                }.buttonStyle(.plain).focusable(false).help("Show notes tagged #" + tag)
              }
            }
          }.scrollIndicators(.hidden)
        }
        Spacer(minLength: 0)
      }
      .lineLimit(1).font(.system(size: 13)).frame(height: 26)
    }
  }
  private func count(_ words: Int) -> some View {
    Text("\(words.formatted()) \(words == 1 ? "word" : "words")")
  }
}
