import Foundation

public struct Override: Hashable, Sendable, Identifiable {
  public let id: UUID
  public let identityId: UUID
  public let preferredProviderId: String
  public let preferredSourceRef: String?
  public let createdAt: Date
  public let deletedAt: Date?

  public init(id: UUID, identityId: UUID, preferredProviderId: String,
              preferredSourceRef: String?, createdAt: Date, deletedAt: Date?) {
    self.id = id
    self.identityId = identityId
    self.preferredProviderId = preferredProviderId
    self.preferredSourceRef = preferredSourceRef
    self.createdAt = createdAt
    self.deletedAt = deletedAt
  }
}
