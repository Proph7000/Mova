import os

/// Unified-logging channels. Stream with:
///   log stream --predicate 'subsystem == "com.andrieiev.mova"' --level debug
enum Log {
    static let tap = Logger(subsystem: "com.andrieiev.mova", category: "tap")
    static let app = Logger(subsystem: "com.andrieiev.mova", category: "app")
}
