import Foundation

/// Mirrors `eko-core::engine::EngineStatus` JSON (`#[serde(rename_all = "camelCase")]`).
public struct EkoEngineStatus: Codable, Equatable {
    public let playing: Bool
    public let posMs: UInt64
    public let durMs: UInt64
    public let bufferedMs: UInt64
    public let rate: UInt32
    public let channels: UInt32
    public let device: String
    public let srcRate: UInt32
    public let devRate: UInt32
    public let bits: UInt32
    public let codec: String
    public let seg: UInt32
    public let uid: String

    public var positionSeconds: Double { Double(posMs) / 1000.0 }
    public var durationSeconds: Double { Double(durMs) / 1000.0 }
    public var bufferedSeconds: Double { Double(bufferedMs) / 1000.0 }
}

/// Mirrors `eko-core::signal_path::SignalPath` JSON (`#[serde(rename_all = "camelCase")]`).
public struct EkoSignalPath: Codable, Equatable {
    public let active: Bool
    public let pure: Bool
    public let eqActive: Bool
    public let attenuated: Bool
    public let rgActive: Bool
    public let resampled: Bool
    public let osResampled: Bool
    public let codec: String
    public let src: String
    public let output: String
    public let engineLabel: String
    public let sealLabel: String
    public let rgLabel: String

    public static let inactive = EkoSignalPath(
        active: false,
        pure: false,
        eqActive: false,
        attenuated: false,
        rgActive: false,
        resampled: false,
        osResampled: false,
        codec: "AUDIO",
        src: "",
        output: "",
        engineLabel: "",
        sealLabel: "",
        rgLabel: "Off"
    )
}

/// Input payload matching `eko-core::signal_path::SealInput` JSON.
public struct EkoSealInput: Codable {
    public struct StreamInfo: Codable {
        public let rate: UInt32
        public let srcRate: UInt32
        public let devRate: UInt32
        public let bits: UInt32
        public let codec: String
        public let device: String
    }

    public struct EqState: Codable {
        public let mode: String
        public let enabled: Bool
        public let preamp: Double
        public let gains: [Double]
        public let paramEnabled: Bool
        public let paramPreamp: Double
        public let paramBands: [ParamBandState]
    }

    public struct ParamBandState: Codable {
        public let filterType: String
        public let gainDb: Double
        public let enabled: Bool
    }

    public let engineActive: Bool
    public let info: StreamInfo?
    public let eq: EqState
    public let volume: Double
    public let replaygainDb: Double?
    public let replaygainMode: String
}

/// Human-readable bit-perfect diagnosis combining `eko-core`'s Seal + lossy stream detection.
public struct BitPerfectReport: Equatable {
    public let isBitPerfect: Bool
    public let isLossySource: Bool
    public let signalPath: EkoSignalPath
    public let reasons: [String]
}
