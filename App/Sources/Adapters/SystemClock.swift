import Foundation

struct SystemClock: ClockPort {
    var now: Double { ProcessInfo.processInfo.systemUptime }
}
