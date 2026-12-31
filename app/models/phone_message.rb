# What a phone automation has sent, kept word for word with what became of it: when a payment is read
# wrongly or not at all, its text is here to look at.
#
# A BLIK payment comes without its amount, so its message waits in the list of operations until the
# person fills the payment in or says there was none.
class PhoneMessage < ApplicationRecord
  include Encryptable

  SOURCES = %w[wallet bank].freeze
  # received: the app broke down before it was done with it. refused: a payment that was not recorded.
  STATUSES = %w[received recorded known blik ignored refused failed].freeze

  belongs_to :user
  belongs_to :entry, optional: true

  if encryption_ready?
    encrypts :content
    encrypts :reply
  end

  validates :source, inclusion: { in: SOURCES }
  validates :status, inclusion: { in: STATUSES }

  scope :newest_first, -> { order(created_at: :desc, id: :desc) }
  scope :unfinished, -> { where(status: "blik", settled_at: nil) }

  # Two notifications of one request to confirm differ in nothing, not even in the second.
  REPEATS_WITHIN = 1.day
  private_constant :REPEATS_WITHIN

  class << self
    # @param reader [QuickEntry, BankNotification] reads the content and records the payment
    # @return [Boolean] what the reader's `save` says
    def take(source, reader, content)
      message = create!(user: reader.user, source: source, content: content.to_h.stringify_keys)
      message.hand_to(reader)
    end

    # The operation a person has written for a payment that came without its amount.
    def settle(id, user:, entry:)
      return if id.blank?

      unfinished.where(user: user).find_by(id: id)&.update!(entry: entry, settled_at: Time.current)
    end
  end

  def hand_to(reader)
    saved = reader.save
    update!(
      status: saved ? reader.status : "refused",
      reply: saved ? reader.message : reader.errors.full_messages.join(" "),
      entry: (reader.entry if saved),
      settled_at: (Time.current if saved && reader.status == :blik && repeated?)
    )
    saved
  rescue StandardError => e
    update_columns(status: "failed", settled_at: nil)
    DebugLogEntry.capture(
      category: "phone_messages", level: "error", message: "A message of a phone broke the app (#{e.class})",
      source: self.class.name, user: user, family: user.family, metadata: { phone_message_id: id }
    )
    raise
  end

  # There was no such payment, or it is in the list already.
  def dismiss!
    update!(settled_at: Time.current)
  end

  def app
    source == "wallet" ? "Wallet" : content["app"].presence
  end

  # When the payment was made, as far as the phone says.
  def happened_at
    BankNotification.time_of(content["date"], now: created_at) || created_at
  end

  # To be sent to whoever mends the reading of it.
  def to_text
    lines = content.map { |field, value| "#{field}: #{value}" }
    [ "#{source}, #{created_at.iso8601}", *lines, "→ #{status}#{": #{reply}" if reply.present?}" ].join("\n")
  end

  private
    def repeated?
      return false if BankNotification.time_of(content["date"], now: created_at).nil?

      user.phone_messages.where(status: "blik", created_at: REPEATS_WITHIN.ago..).where.not(id: id)
          .any? { |other| other.content == content }
    end
end
