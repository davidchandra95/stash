import CryptoKit
import Foundation
import StashDocument

extension OpenNote {
  /// Fold state belongs to this Mac. Keep note text out of the preferences file.
  func rememberFolds(in defaults: UserDefaults = .standard) {
    let name = "heading-folds." + id
    let fingerprint = { (key: String) in Data(SHA256.hash(data: Data(key.utf8))) }
    var saved = Set(defaults.array(forKey: name) as? [Data] ?? [])
    if !saved.isEmpty {
      let keys = HeadingFolds.keys(in: doc)
      view.restoreFolds(Set(keys.compactMap { saved.contains(fingerprint($0.value)) ? $0.key : nil }))
    }
    view.onFoldsChanged = { [weak self] in
      guard let self else { return }
      let positions = self.view.folds.ranges.keys
      var next = Set<Data>()
      if !positions.isEmpty {
        let keys = HeadingFolds.keys(in: self.doc)
        next = Set(positions.compactMap { keys[$0].map(fingerprint) })
      }
      guard saved != next else { return }
      saved = next
      if saved.isEmpty { defaults.removeObject(forKey: name) }
      else { defaults.set(Array(saved), forKey: name) }
    }
  }
}
