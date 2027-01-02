# A notification of a bank's app, passed on by a phone automation as it came. Only the wordings of a
# card payment seen in real notifications are read. Everything else is left alone, not guessed at:
# banks also send adverts and reminders with sums of money in them.
class BankNotification
  include ActiveModel::Model

  # `amount` as displayed, without the minus some banks put before it.
  Payment = Data.define(:amount, :shop)

  # The second one may go on with an offer to split the bill. Without the colon only a bare amount is a
  # payment: the same word also begins sentences about payments that are declined or still to come.
  REVOLUT_PAYMENTS = [
    /\A[^\p{L}\p{N}]*Оплата: ?(?<amount>.+)\z/,
    /\A[^\p{L}\p{N}]*Оплата (?<amount>\d[\d ,.]*[^\s\d,.]+)(?:\. ?Нажмите, чтобы разделить.*)?\z/
  ].freeze

  MILLENNIUM_PAYMENTS = [
    /\ADebit card payment: ?Amount: ?[-−](?<amount>.+?), ?Card: ?.+\z/,
    /\APłatność kartą debetową: ?Kwota: ?[-−](?<amount>.+?), ?Karta: ?.+\z/
  ].freeze
  # All the bank ever says about a BLIK payment: neither the amount nor the shop.
  MILLENNIUM_BLIK = [
    /\ATap here to confirm BLIK transaction/,
    /\APotwierdź transakcję BLIK/
  ].freeze

  # A phone passes a notification on at once. Any other time is a mistake of the automation.
  PLAUSIBLE_AGE = -5.minutes..2.days

  # @return [ActiveSupport::TimeWithZone, nil] nil when it is not to the second or makes no sense
  def self.time_of(date, now: Time.current)
    time = Time.iso8601(date.to_s.strip).in_time_zone
    time if PLAUSIBLE_AGE.cover?(now - time)
  rescue ArgumentError
    nil
  end

  # The bank and Wallet tell of a payment within seconds of each other, in either order.
  WALLET_POLL = 0.5.seconds

  attr_accessor :user, :app, :title, :body, :date
  # How long to hold the message back for Wallet, which shows one of its own. Not at all by default.
  attr_accessor :wallet_wait
  # :recorded, :known (there was an operation of this payment already), :blik, :ignored
  attr_reader :status, :entry, :message

  # @return [Boolean] false when it is a payment that could not be recorded
  def save
    if payment
      record
    else
      @status = blik? ? :blik : :ignored
      @message = I18n.t("bank_notifications.blik") if blik?
      true
    end
  end

  private
    def record
      quick_entry = QuickEntry.new(
        user: user, amount: payment.amount, merchant: payment.shop, notes: (note if payment.shop.blank?),
        reported_by: "bank", paid_at: sent_at, key: key
      )
      unless quick_entry.save
        errors.merge!(quick_entry.errors)
        return false
      end

      @entry = quick_entry.entry
      @status = quick_entry.status
      @message = message_about(quick_entry.outcome)
      @message = nil if message && told_by_wallet_soon?
      true
    end

    # Nothing is said twice: Wallet's own automation has shown its message already.
    def message_about(outcome)
      amount = entry.amount_money.format

      case outcome
      when :created
        payment.shop.present? ? "#{amount} · #{entry.name}" : I18n.t("bank_notifications.no_shop", amount: amount)
      when :bill then I18n.t("bank_notifications.bill", amount: amount, name: entry.name)
      when :typed then I18n.t("bank_notifications.typed", amount: amount, name: entry.name)
      end
    end

    # To be asked only after the payment is saved: until then Wallet's request waits for its lock.
    def told_by_wallet_soon?
      (wallet_wait.to_f / WALLET_POLL).ceil.times.any? do
        sleep WALLET_POLL
        QuickEntry::Reports.told_by?("wallet", entry)
      end
    end

    def payment
      return @payment if defined?(@payment)

      @payment = case bank
      when "revolut"
        match = REVOLUT_PAYMENTS.lazy.filter_map { |pattern| pattern.match(lines.first.to_s) }.first
        Payment.new(amount: match[:amount], shop: tidy(title)) if match && tidy(title).present?
      when "millennium"
        match = MILLENNIUM_PAYMENTS.lazy.filter_map { |pattern| pattern.match(lines.join(" ")) }.first
        Payment.new(amount: match[:amount], shop: nil) if match
      end
    end

    def blik?
      bank == "millennium" && [ title, body ].any? { |text| MILLENNIUM_BLIK.any? { |pattern| pattern.match?(tidy(text)) } }
    end

    def bank
      name = tidy(app).downcase
      %w[revolut millennium].find { |known| name.include?(known) }
    end

    def lines
      @lines ||= body.to_s.lines.map { |line| tidy(line) }.compact_blank
    end

    # Direction marks and non-breaking spaces come with amounts, decomposed letters with some phones.
    def tidy(text)
      text.to_s.unicode_normalize(:nfc).gsub(/[\u200B-\u200F\u202A-\u202E\u2060-\u2069\uFEFF]/, "").squish
    end

    def note
      I18n.t("bank_notifications.note", bank: tidy(app), time: I18n.l(sent_at || Time.current, format: "%H:%M"))
    end

    def sent_at
      return @sent_at if defined?(@sent_at)

      @sent_at = self.class.time_of(date)
    end

    # Without a time to the second, two equal payments of one minute would pass for one sent twice.
    def key
      Digest::SHA256.hexdigest([ bank, title, body, sent_at.iso8601 ].join("\n")) if sent_at
    end
end
