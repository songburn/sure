# Brings a history imported from another app into shape, once: gathers past trips, then moves
# transactions into the agreed categories and removes the emptied ones. What to do comes from
# a private JSON file (family/deploy/README.md, "Correcting the history"), so nothing about the
# family's money is in the code. Run through lib/tasks/family_history.rake.
#
# A preview does the same work and rolls it back, so it shows exactly what applying would do.
# Transactions are found by the category they have now: one moved elsewhere by hand is left alone.
class Family::HistoryCorrection
  Error = Class.new(StandardError)

  attr_reader :family, :plan, :report

  def initialize(family, plan)
    @family = family
    @plan = plan
    @report = []
  end

  def preview
    run(keep: false)
  end

  def apply!
    run(keep: true)
  end

  private
    def run(keep:)
      @report = []

      ActiveRecord::Base.transaction(requires_new: true) do
        before = fingerprint
        # Both read the old categories, so they come before the categories change.
        gather_trips
        exceptions = find_exceptions
        arrange_categories
        move_exceptions(exceptions)
        raise Error, "Amounts or dates changed; nothing was saved" unless fingerprint == before

        say :totals
        totals.each { |name, count, sum| say :total, name: name, count: count, sum: money(sum) }
        raise ActiveRecord::Rollback unless keep
      end

      report
    end

    def gather_trips
      plan.fetch("trips", []).each do |attributes|
        dates = Date.iso8601(attributes.fetch("starts_on"))..Date.iso8601(attributes.fetch("ends_on"))
        trip = family.trips.where("starts_on <= ? AND ends_on >= ?", dates.end, dates.begin).first
        say(trip ? :trip_exists : :trip_added, name: trip&.name || attributes.fetch("name"), dates: dates_label(dates))
        trip ||= family.trips.create!(name: attributes.fetch("name"), starts_on: dates.begin, ends_on: dates.end, currency: attributes["currency"])

        found = in_categories(plan.fetch("trip_categories")).where(entries: { date: dates }).to_a
        found += attributes.fetch("also", []).filter_map { |payment| find_payment(payment) }
        found.uniq.each { |transaction| trip.add(transaction) }
        say :trip_filled, count: found.uniq.size, sum: money(found.uniq.sum { |transaction| transaction.entry.amount })
      end
    end

    # A payment made outside the dates of its trip, such as tickets.
    def find_payment(payment)
      matches = in_categories(plan.fetch("trip_categories"))
        .where(entries: { date: Date.iso8601(payment.fetch("date")), amount: payment.fetch("amount").to_d }).to_a
      return matches.first if matches.one?

      say :payment_unclear, date: payment["date"], amount: payment["amount"], count: matches.size
      nil
    end

    def find_exceptions
      plan.fetch("exceptions", []).map do |exception|
        scope = in_categories(exception.fetch("from"))
        scope = scope.where("ABS(entries.amount) < ?", exception["below"]) if exception["below"]
        if (names = exception["names"])
          patterns = names.map { |name| "%#{ActiveRecord::Base.sanitize_sql_like(name)}%" }
          scope = scope.where("entries.name ILIKE ANY (ARRAY[:patterns]) OR entries.notes ILIKE ANY (ARRAY[:patterns])", patterns: patterns)
        end
        [ exception, scope.map(&:id) ]
      end
    end

    def move_exceptions(exceptions)
      exceptions.each do |exception, ids|
        next if ids.empty?

        target = find!(exception.fetch("to"))
        transactions = family.transactions.where(id: ids).includes(:entry).to_a
        Transaction.reassign_category!(family.transactions.where(id: ids), target.id)
        say :exception, from: exception.fetch("from").join(", "), to: target.name, count: ids.size
        transactions.sort_by { |transaction| transaction.entry.date }.each do |transaction|
          say :exception_row, date: transaction.entry.date.iso8601, sum: money(transaction.entry.amount), name: transaction.entry.name
        end
      end
    end

    # {"Main": {"Subcategory": ["Old name", ...], "": ["Old name", ...]}}; "" is the main one itself.
    def arrange_categories
      mains = plan.fetch("categories")

      mains.each do |main_name, subcategories|
        main = find(main_name) || create(main_name, nil)
        raise Error, "«#{main_name}» is a subcategory, expected a main one" if main.parent_id

        subcategories.each do |name, old_names|
          target = name.empty? ? main : subcategory(name, main, old_names - mains.keys)
          (old_names - [ target.name ]).filter_map { |old_name| find(old_name) }.each do |old|
            mains.key?(old.name) ? move_directly(old, target) : merge(old, target)
          end
        end
      end
    end

    # Renaming one of the old categories keeps its rules, bills and icon.
    def subcategory(name, main, old_names)
      category = find(name)
      if category.nil? && (category = old_names.filter_map { |old_name| find(old_name) }.first)
        say :renamed, from: category.name, to: name, count: category.transactions.count
        category.name = name
      end
      return create(name, main) if category.nil?

      raise Error, "«#{name}» has subcategories of its own" if category.subcategories.exists?
      say :reparented, name: name, main: main.name if category.parent_id != main.id
      category.update!(parent: main)
      category
    end

    def merge(old, target)
      say :merged, from: old.name, to: target.name, count: old.transactions.count
      rules = Rule::Action.where(value: old.id).update_all(value: target.id, updated_at: Time.current)
      rules += Rule::Condition.where(value: old.id).update_all(value: target.id, updated_at: Time.current)
      bills = family.recurring_transactions.where(category_id: old.id).update_all(category_id: target.id, updated_at: Time.current)
      say :followed, rules: rules, bills: bills if (rules + bills).positive?

      Category::Merger.new(family: family, target_category: target, source_categories: [ old ]).merge!
    end

    # A main category that was also used by itself: it stays, only its own transactions move.
    def move_directly(main, target)
      count = main.transactions.count
      return if count.zero?

      say :moved, from: main.name, to: target.name, count: count
      Transaction.reassign_category!(family.transactions.where(category_id: main.id), target.id)
    end

    def create(name, main)
      say :created, name: name
      attributes = plan.dig("looks", name) || {}
      family.categories.create!(name: name, parent: main, color: attributes["color"] || main&.color || Category::COLORS.first,
                                lucide_icon: attributes["icon"] || "shapes")
    end

    def find(name) = family.categories.find_by(name: name)

    def find!(name) = find(name) || raise(Error, "There is no category «#{name}»")

    def in_categories(names)
      family.transactions.joins(:entry, :category).includes(:entry).where(categories: { name: names }).order("entries.date")
    end

    # What must stay the same whatever happens to categories and tags.
    def fingerprint
      family.entries.order(:id).pluck(:id, :account_id, :date, :amount, :currency, :name)
    end

    def totals
      family.transactions.joins(:entry, :category).joins("LEFT JOIN categories mains ON mains.id = categories.parent_id")
        .where(entries: { currency: family.currency })
        .group("COALESCE(mains.name, categories.name)").pluck(Arel.sql("COALESCE(mains.name, categories.name), COUNT(*), SUM(entries.amount)"))
        .sort_by { |_, _, sum| -sum }
    end

    def say(key, **values)
      report << I18n.t(key, scope: "family_history_correction", locale: family.locale, **values)
    end

    def money(amount) = I18n.with_locale(family.locale) { Money.new(amount, family.currency).format }

    def dates_label(dates) = "#{dates.begin.iso8601} – #{dates.end.iso8601}"
end
