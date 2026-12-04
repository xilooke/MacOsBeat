import Foundation
import os

public final class AudioRingBuffer: @unchecked Sendable {
    private var buffer: [Float]
    private let capacity: Int
    private var writeIndex: Int = 0
    private var totalWritten: Int = 0
    private var lock = os_unfair_lock_s()

    public init(capacity: Int = 8192) {
        self.capacity = max(1024, capacity)
        self.buffer = [Float](repeating: 0, count: self.capacity)
    }

    public func append(_ samples: UnsafePointer<Float>, count: Int) {
        guard count > 0 else { return }
        os_unfair_lock_lock(&lock)
        if count >= capacity {
            let start = count - capacity
            for i in 0..<capacity {
                buffer[i] = samples[start + i]
            }
            writeIndex = 0
            totalWritten += count
        } else {
            let firstPart = min(count, capacity - writeIndex)
            for i in 0..<firstPart {
                buffer[writeIndex + i] = samples[i]
            }
            let remaining = count - firstPart
            for i in 0..<remaining {
                buffer[i] = samples[firstPart + i]
            }
            writeIndex = (writeIndex + count) % capacity
            totalWritten += count
        }
        os_unfair_lock_unlock(&lock)
    }

    public func readLatest(into output: inout [Float]) -> Bool {
        let count = output.count
        guard count > 0, count <= capacity else { return false }

        os_unfair_lock_lock(&lock)
        guard totalWritten >= count else {
            os_unfair_lock_unlock(&lock)
            return false
        }
        let start = (writeIndex - count + capacity) % capacity
        let firstPart = min(count, capacity - start)
        for i in 0..<firstPart {
            output[i] = buffer[start + i]
        }
        let remaining = count - firstPart
        for i in 0..<remaining {
            output[firstPart + i] = buffer[i]
        }
        os_unfair_lock_unlock(&lock)
        return true
    }

    public func reset() {
        os_unfair_lock_lock(&lock)
        for i in 0..<capacity { buffer[i] = 0 }
        writeIndex = 0
        totalWritten = 0
        os_unfair_lock_unlock(&lock)
    }
}
