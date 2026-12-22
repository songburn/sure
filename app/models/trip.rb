# A tag with dates. The tag marks the trip's transactions, so the tag filters of the
# transactions list and of Reports work for trips too, and categories stay ordinary.
# Spending recorded by hand or by a phone during the trip gets the tag by itself
# (Trip.mark); everything else is added with the tag or through Trip::Collection.
class Trip < ApplicationRecord
  belongs_to :family
  belongs_to :tag, autosave: true
  # nil: the whole family travels.
  belongs_to :traveler, class_name: "User", optional: true

  attr_writer :name

  normalizes :currency, with: ->(code) { code.strip.upcase.presence }

  before_validation :apply_name
  after_save { @name = nil }

  validates :name, :starts_on, :ends_on, presence: true
  validates :ends_on, comparison: { greater_than_or_equal_to: :starts_on }, if: -> { starts_on && ends_on }
  validate :name_is_free
  validate :currency_is_known
  validate :traveler_is_in_family

  scope :newest_first, -> { order(starts_on: :desc, created_at: :desc) }
  scope :covering, ->(date) { where("trips.starts_on <= :date AND trips.ends_on >= :date", date: date) }

  class << self
    # The trip this user is on at the date. Their own trip wins over the family's.
    def for(user, on: Date.current)
      where(family_id: user.family_id, traveler_id: [ nil, user.id ])
        .covering(on)
        .order(Arel.sql("trips.traveler_id IS NULL"), starts_on: :desc)
        .first
    end

    # Puts new spending the user has just recorded into the trip they are on. The tag is
    # not locked, so rules can still add theirs, and nothing adds it back once removed.
    def mark(entry, user:)
      return unless entry.transaction? && entry.amount.positive? && !entry.transaction.transfer?

      self.for(user, on: entry.date)&.add(entry.transaction)
    end
  end

  def name
    @name || tag&.name
  end

  def dates
    starts_on..ends_on
  end

  def current?
    dates.cover?(Date.current)
  end

  def upcoming?
    starts_on > Date.current
  end

  # Days of the trip so far, all of them once it is over.
  def days_passed
    upcoming? ? 0 : ([ ends_on, Date.current ].min - starts_on).to_i + 1
  end

  def add(transaction)
    transaction.with_lock { transaction.taggings.find_or_create_by!(tag: tag) }
    transaction.tags.reset
  end

  def remove(transaction)
    transaction.with_lock { transaction.taggings.where(tag: tag).destroy_all }
    transaction.tags.reset
  end

  # The mark goes, the transactions stay.
  def destroy_with_tag!
    tag.destroy!
  end

  private
    # A new trip takes over an existing tag of that name; an existing one renames its tag.
    def apply_name
      return if @name.nil?

      @name = @name.to_s.squish
      return if @name.blank? || family.nil?

      if persisted?
        tag.name = @name
      else
        self.tag = Tag.find_by(family: family, name: @name) || Tag.new(family: family, name: @name, color: Tag::COLORS.sample)
      end
    end

    def name_is_free
      return if tag.nil?

      taken = if persisted?
        Tag.where(family_id: family_id, name: tag.name).where.not(id: tag_id).exists?
      else
        tag.persisted? && Trip.exists?(tag: tag)
      end
      errors.add(:name, :taken) if taken
    end

    def currency_is_known
      return if currency.nil?

      errors.add(:currency, :inclusion) unless Money::Currency.all.key?(currency.downcase)
    end

    def traveler_is_in_family
      errors.add(:traveler, :invalid) if traveler && traveler.family_id != family_id
    end
end
