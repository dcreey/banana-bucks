import CloudKit

/// How an event is stored in iCloud: one immutable record per event, named after its author and sequence number, in
/// the zone that belongs to the shared trip. Because events never change, saving one twice can never conflict.
extension SyncEvent {
    static let recordType = "Event"

    func record(in zone: CKRecordZone.ID) -> CKRecord {
        let r = CKRecord(recordType: Self.recordType, recordID: CKRecord.ID(recordName: id, zoneID: zone))
        r["author"] = author as CKRecordValue
        r["seq"] = seq as CKRecordValue
        r["lamport"] = lamport as CKRecordValue
        r["scope"] = scope as CKRecordValue
        r["kind"] = kind.rawValue as CKRecordValue
        r["entity"] = entity as CKRecordValue
        r["entityID"] = entityID as CKRecordValue
        r["time"] = time as CKRecordValue
        r["authorName"] = authorName as CKRecordValue
        r["person"] = person as CKRecordValue
        if let payload { r["payload"] = payload as CKRecordValue }
        return r
    }

    init?(record r: CKRecord) {
        guard r.recordType == Self.recordType,
              let author = r["author"] as? String, let seq = r["seq"] as? Int, let lamport = r["lamport"] as? Int,
              let scope = r["scope"] as? String, let kindRaw = r["kind"] as? String, let kind = Kind(rawValue: kindRaw),
              let entity = r["entity"] as? String, let entityID = r["entityID"] as? String,
              let time = r["time"] as? Date else { return nil }
        self.init(author: author, seq: seq, lamport: lamport, scope: scope, kind: kind, entity: entity, entityID: entityID,
                  time: time, authorName: r["authorName"] as? String ?? "", payload: r["payload"] as? Data,
                  person: r["person"] as? String ?? author)
    }
}
