//
//  RecordingConfiguration.swift
//  LiveFin
//
//  Created by KPGamingz on 7/6/26.
//


import Foundation

// MARK: - App Models

struct RecordingConfiguration: Equatable {
    var prePaddingSeconds: Int = 0
    var postPaddingSeconds: Int = 0
    var isSeriesTimer: Bool = false
    var recordAnyTime: Bool = false
    var recordAnyChannel: Bool = false
    var recordNewOnly: Bool = false
}

struct NotificationConfiguration: Equatable {
    var notificationBufferSeconds: Int = 300 // Default 5 minutes before
    var notifySeries: Bool = false
    var notifyNewEpisodesOnly: Bool = false
    var repeatNotification: Bool = false
    var notifyOnFinish: Bool = false
}

// MARK: - API Response Models

// Decodes the default padding settings from the server
struct JFDefaultTimerResponse: Decodable {
    let PrePaddingSeconds: Int?
    let PostPaddingSeconds: Int?
}

// Decodes the ID returned after successfully scheduling a recording
struct JFTimerResponse: Decodable {
    let Id: String
}

// Cached ISO8601 formatters to prevent heavy allocations on every date access
private enum ISO8601FormatterCache {
    private static let lock = NSLock()
    static let fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    static let standard: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
    
    static func parse(_ string: String?) -> Date? {
        guard let string, !string.isEmpty else { return nil }
        lock.lock()
        defer { lock.unlock() }
        return fractional.date(from: string) ?? standard.date(from: string)
    }
}

/// Wrapper that allows array decoding to skip individual malformed elements instead of failing the entire response.
struct LossyDecodableElement<T: Decodable>: Decodable {
    let value: T?
    
    init(from decoder: Decoder) throws {
        self.value = try? T(from: decoder)
    }
}

// Represents an active timer returned by the server for scheduled items
struct JFTimer: Identifiable, Codable {
    let Id: String
    let ProgramId: String?
    let ChannelId: String?
    let Name: String?
    let Overview: String?
    let StartDate: String?
    let EndDate: String?
    private(set) var ChannelName: String?
    let Status: String?
    let PrePaddingSeconds: Int?
    let PostPaddingSeconds: Int?
    let SeriesTimerId: String?
    
    struct JFProgramInfo: Codable {
        let Id: String?
        let ImageTags: [String: String]?
    }
    let ProgramInfo: JFProgramInfo?
    
    // Pre-parsed cached dates to eliminate expensive parsing during sorting and UI rendering
    let parsedStartDate: Date?
    let parsedEndDate: Date?
    
    // Conforms to Identifiable using Jellyfin's uppercase Id
    var id: String { Id }
    
    func withFallbackChannelName(_ name: String) -> JFTimer {
        guard ChannelName?.isEmpty != false, !name.isEmpty else { return self }
        var timer = self
        timer.ChannelName = name
        return timer
    }

    var primaryImageTag: String? {
        ProgramInfo?.ImageTags?["Primary"]
    }
    
    enum CodingKeys: String, CodingKey {
        case Id, ProgramId, ChannelId, Name, Overview, StartDate, EndDate
        case ChannelName, Status, PrePaddingSeconds, PostPaddingSeconds
        case SeriesTimerId, ProgramInfo
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.Id = try container.decode(String.self, forKey: .Id)
        self.ProgramId = try container.decodeIfPresent(String.self, forKey: .ProgramId)
        self.ChannelId = try container.decodeIfPresent(String.self, forKey: .ChannelId)
        self.Name = try container.decodeIfPresent(String.self, forKey: .Name)
        self.Overview = try container.decodeIfPresent(String.self, forKey: .Overview)
        self.StartDate = try container.decodeIfPresent(String.self, forKey: .StartDate)
        self.EndDate = try container.decodeIfPresent(String.self, forKey: .EndDate)
        self.ChannelName = try container.decodeIfPresent(String.self, forKey: .ChannelName)
        self.Status = try container.decodeIfPresent(String.self, forKey: .Status)
        self.PrePaddingSeconds = try container.decodeIfPresent(Int.self, forKey: .PrePaddingSeconds)
        self.PostPaddingSeconds = try container.decodeIfPresent(Int.self, forKey: .PostPaddingSeconds)
        self.SeriesTimerId = try container.decodeIfPresent(String.self, forKey: .SeriesTimerId)
        self.ProgramInfo = try container.decodeIfPresent(JFProgramInfo.self, forKey: .ProgramInfo)
        
        self.parsedStartDate = ISO8601FormatterCache.parse(self.StartDate)
        self.parsedEndDate = ISO8601FormatterCache.parse(self.EndDate)
    }
    
    init(
        Id: String,
        ProgramId: String? = nil,
        ChannelId: String? = nil,
        Name: String? = nil,
        Overview: String? = nil,
        StartDate: String? = nil,
        EndDate: String? = nil,
        ChannelName: String? = nil,
        Status: String? = nil,
        PrePaddingSeconds: Int? = nil,
        PostPaddingSeconds: Int? = nil,
        SeriesTimerId: String? = nil,
        ProgramInfo: JFProgramInfo? = nil
    ) {
        self.Id = Id
        self.ProgramId = ProgramId
        self.ChannelId = ChannelId
        self.Name = Name
        self.Overview = Overview
        self.StartDate = StartDate
        self.EndDate = EndDate
        self.ChannelName = ChannelName
        self.Status = Status
        self.PrePaddingSeconds = PrePaddingSeconds
        self.PostPaddingSeconds = PostPaddingSeconds
        self.SeriesTimerId = SeriesTimerId
        self.ProgramInfo = ProgramInfo
        self.parsedStartDate = ISO8601FormatterCache.parse(StartDate)
        self.parsedEndDate = ISO8601FormatterCache.parse(EndDate)
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Id, forKey: .Id)
        try container.encodeIfPresent(ProgramId, forKey: .ProgramId)
        try container.encodeIfPresent(ChannelId, forKey: .ChannelId)
        try container.encodeIfPresent(Name, forKey: .Name)
        try container.encodeIfPresent(Overview, forKey: .Overview)
        try container.encodeIfPresent(StartDate, forKey: .StartDate)
        try container.encodeIfPresent(EndDate, forKey: .EndDate)
        try container.encodeIfPresent(ChannelName, forKey: .ChannelName)
        try container.encodeIfPresent(Status, forKey: .Status)
        try container.encodeIfPresent(PrePaddingSeconds, forKey: .PrePaddingSeconds)
        try container.encodeIfPresent(PostPaddingSeconds, forKey: .PostPaddingSeconds)
        try container.encodeIfPresent(SeriesTimerId, forKey: .SeriesTimerId)
        try container.encodeIfPresent(ProgramInfo, forKey: .ProgramInfo)
    }
}

// Represents an active series timer returned by the server
struct JFSeriesTimer: Identifiable, Codable {
    let Id: String
    let ChannelId: String?
    let Name: String?
    let RecordAnyTime: Bool?
    let RecordNewOnly: Bool?
    let RecordAnyChannel: Bool?
    let PrePaddingSeconds: Int?
    let PostPaddingSeconds: Int?
    let SeriesId: String? // Note: not actually part of Jellyfin's SeriesTimerInfoDto; the server never populates this.
    let ProgramId: String?
    let ImageTags: [String: String]?
    
    // These come straight off SeriesTimerInfoDto and are the reliable source for series
    // artwork -- ProgramId only points at the one-off EPG entry that spawned the rule,
    // which is frequently gone by the time the timer is displayed.
    let ParentPrimaryImageItemId: String?
    let ParentPrimaryImageTag: String?
    let ParentThumbItemId: String?
    let ParentThumbImageTag: String?
    
    // Server wraps many program details in an inner ProgramInfo object
    struct JFProgramInfo: Codable {
        let Id: String?
        let ImageTags: [String: String]?
    }
    let ProgramInfo: JFProgramInfo?
    
    var fallbackImageTag: String?
    var fallbackProgramId: String?
    
    // Coalesce fallback checks for the Primary image tag across known locations
    var primaryImageTag: String? {
        ParentPrimaryImageTag ?? ImageTags?["Primary"] ?? ProgramInfo?.ImageTags?["Primary"] ?? fallbackImageTag
    }
    
    var effectiveProgramId: String {
        ParentPrimaryImageItemId ?? ProgramInfo?.Id ?? ProgramId ?? SeriesId ?? fallbackProgramId ?? Id
    }
    
    var id: String { Id }
}
