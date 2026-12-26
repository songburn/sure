# The rule of one shop, written from the category a person picked for one of its operations: a
# payment sent by a phone comes with the shop's name alone, and the next one gets this category.
#
# Rules run from the top and the first one to set a category wins, so what counts is the rule that
# decides for this operation now. When that is a broader one («Groceries» with ten shops in it), it
# stays as it is and the shop's own rule goes above it.
class Rule::ShopCategory
  # How far the category reaches when other operations of the shop have a different one.
  REACHES = %w[this new all].freeze
  # Putting old history in order says nothing about the shop today.
  RECENT = 30.days
  NAME_OPERATORS = %w[starts_with like =].freeze

  def initialize(transaction)
    @transaction = transaction
    @entry = transaction.entry
    @family = @entry.account.family
  end

  # @return [String] what the names of the shop's operations begin with
  def name
    @name ||= Rule::ShortName.of(@entry.name.to_s.squish)
  end

  # Writes the rule unless other operations would change with it.
  # @return [Symbol, nil] :ask when a person has to say how far the category reaches
  def learn!
    return unless learnable?

    locked do
      next if own_rule && (!own_rule.active? || own_rule.category_settled?)
      next if deciding_rule && category_id_of(deciding_rule) == @transaction.category_id.to_s
      next :ask if others.exists?

      write_rule!(@transaction.category_id)
      nil
    end
  end

  # @param reach [String] one of REACHES
  # @param editable_entries [ActiveRecord::Relation] entries this person may recategorize
  def answer!(reach, editable_entries:)
    return unless learnable?

    locked do
      case reach
      when "this"
        usual = usual_category_id
        write_rule!(usual, settled: true) if usual
      when "new"
        # Locked, they stay what they are when the rule runs.
        others.find_each { |other| other.lock_attr!(:category_id) }
        write_rule!(@transaction.category_id)
      when "all"
        Transaction.reassign_category!(others.where(entries: { id: editable_entries.select(:id) }), @transaction.category_id)
        write_rule!(@transaction.category_id)
      end
    end
  end

  def others_count
    others.count
  end

  private
    # One writer at a time per family, so two quick taps don't make two rules.
    def locked
      Rule.transaction do
        Rule.lock_positions!(@family)
        yield
      end
    end

    # Money between own accounts, its fees, parts of a split and bills have categories of their own.
    def learnable?
      @transaction.category_id.present? && @entry.date >= RECENT.ago.to_date &&
        !@transaction.transfer? && @transaction.transfer.nil? && @transaction.transfer_id.nil? &&
        !@entry.split_child? && !@entry.split_parent? &&
        @entry.recurring_allocations.none? &&
        name.length >= Rule::ShortName::MIN_LENGTH &&
        !FilledInNames.new(@family).include?(@entry.name)
    end

    # Operations of the shop that running the rule with the new category would change.
    def others
      @others ||= Rule.new(family: @family, resource_type: "transaction", effective_date: starts_on, conditions: shop_conditions)
        .matching_resources
        .enrichable(:category_id)
        .where.not(category_id: [ nil, @transaction.category_id ])
        .where.not(id: @transaction.id)
    end

    # A new rule begins with the operation it came from, so of those already there it fills the later
    # ones without a category. One that goes above a broader rule begins where that one does.
    def starts_on
      deciding_rule ? deciding_rule.effective_date : [ @entry.date, Date.current ].min
    end

    def usual_category_id
      ids = [ (category_id_of(deciding_rule) if deciding_rule), others.group(:category_id).count.max_by(&:last)&.first ]
      ids.compact.find { |id| @family.categories.exists?(id: id) }
    end

    def write_rule!(category_id, settled: false)
      above = deciding_rule unless deciding_rule == own_rule
      rule = own_rule || Rule.new(family: @family, name: name, resource_type: "transaction", active: true, apply_immediately: true)
      rule.effective_date = starts_on unless rule == deciding_rule
      rule.category_settled = settled
      rule.conditions = shop_conditions unless spares_transfers?(rule)

      if (action = category_action_of(rule))
        action.update!(value: category_id)
      else
        rule.actions.build(action_type: "set_transaction_category", value: category_id)
      end

      rule.save!
      Rule::Layout.new(@family).place_before_rule!(rule, above) if above
      rule
    end

    def deciding_rule
      return @deciding_rule if defined?(@deciding_rule)

      @deciding_rule = rules.find do |rule|
        rule.active? && category_action_of(rule) && name_fits?(rule) && rule.matches_transaction?(@transaction)
      end
    end

    # The rule about this shop and nothing else, also one written by hand.
    def own_rule
      return @own_rule if defined?(@own_rule)

      @own_rule = rules.find do |rule|
        names, rest = rule.conditions.partition { |condition| condition.condition_type == "transaction_name" }

        names.one? && NAME_OPERATORS.include?(names.first.operator) && names.first.value.to_s.squish.casecmp?(name) &&
          rest.all? { |condition| any_money?(condition) } && category_action_of(rule)
      end
    end

    def rules
      @rules ||= @family.rules.where(resource_type: "transaction").includes(:actions, conditions: :sub_conditions).ordered.to_a
    end

    # Spares a query for each rule of another shop.
    def name_fits?(rule)
      own_name = @entry.name.to_s.squish.downcase

      rule.conditions.all? do |condition|
        next true unless condition.condition_type == "transaction_name"

        case condition.operator
        when "starts_with" then own_name.start_with?(condition.value.to_s.squish.downcase)
        when "like" then own_name.include?(condition.value.to_s.squish.downcase)
        else true
        end
      end
    end

    # The beginning of the name rather than any part of it: «Transfer fee — Transfer to Revolut» is
    # not a purchase at Revolut. Both income and expense, so a refund gets the shop's category.
    def shop_conditions
      operator = @entry.name.to_s.squish.downcase.start_with?(name.downcase) ? "starts_with" : "like"
      money = Rule::Condition.new(condition_type: "compound", operator: "or")
      %w[expense income].each { |type| money.sub_conditions.build(condition_type: "transaction_type", operator: "=", value: type) }

      [ Rule::Condition.new(condition_type: "transaction_name", operator: operator, value: name), money ]
    end

    def spares_transfers?(rule)
      rule.conditions.any? { |condition| any_money?(condition) }
    end

    def any_money?(condition)
      condition.compound? && condition.operator == "or" &&
        condition.sub_conditions.map { |sub| [ sub.condition_type, sub.value ] }.sort == [ %w[transaction_type expense], %w[transaction_type income] ]
    end

    def category_action_of(rule)
      rule.actions.find { |action| action.action_type == "set_transaction_category" }
    end

    def category_id_of(rule)
      category_action_of(rule).value.to_s
    end
end
