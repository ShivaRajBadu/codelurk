// What the whole engine stands on. Outside macOS, Foundation would bring over 30 MB of language data that nothing here needs.
#if canImport(FoundationEssentials) && !canImport(Darwin)
@_exported import FoundationEssentials
@_exported import Dispatch
#else
@_exported import Foundation
#endif
#if canImport(Glibc)
@_exported import Glibc
#endif
