extension String {
    /// The text a C call left in a buffer this process owns: the bytes before the first NUL, read as UTF-8
    /// with invalid sequences repaired. It is what `String(cString:)` did when handed the array itself, an
    /// overload the standard library has deprecated (#393). The search never leaves the array: a buffer with
    /// no NUL in it stops the process, as it did there, where the pointer overload would read past the end.
    init(nulTerminated buffer: [CChar]) {
        guard let end = buffer.firstIndex(of: 0) else {
            preconditionFailure("input of String.init(nulTerminated:) must be null-terminated")
        }
        self.init(decoding: buffer[..<end].map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}
