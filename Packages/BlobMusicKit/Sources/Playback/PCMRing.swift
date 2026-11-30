import Foundation

public final class PCMRing: @unchecked Sendable {
  private var storage: [Float]
  private var readIndex = 0
  private var writeIndex = 0
  private var count = 0
  private let lock = NSLock()

  public init(capacity: Int) {
    storage = [Float](repeating: 0, count: max(1, capacity))
  }

  public var available: Int {
    lock.lock(); defer { lock.unlock() }
    return count
  }

  @discardableResult
  public func write(_ samples: [Float]) -> Int {
    lock.lock(); defer { lock.unlock() }
    var written = 0
    for sample in samples where count < storage.count {
      storage[writeIndex] = sample
      writeIndex = (writeIndex + 1) % storage.count
      count += 1
      written += 1
    }
    return written
  }

  public func read(count requested: Int) -> [Float] {
    lock.lock(); defer { lock.unlock() }
    let n = min(requested, count)
    guard n > 0 else { return [] }
    var out = [Float](repeating: 0, count: n)
    for i in 0..<n {
      out[i] = storage[readIndex]
      readIndex = (readIndex + 1) % storage.count
    }
    count -= n
    return out
  }
}
