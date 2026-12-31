# frozen_string_literal: true

# Expenses from phone automations. Success and failure both carry a `message` in the
# user's language, so the automation can show it as a notification without branching.
class Api::V1::QuickEntriesController < Api::V1::BaseController
  before_action -> { authorize_scope!(:write) }
  # Localize resolves the locale before API authentication, when the user is unknown.
  skip_around_action :switch_locale
  around_action :switch_locale

  def create
    quick_entry = QuickEntry.new(user: current_resource_owner, **quick_entry_params)
    unless PhoneMessage.take("wallet", quick_entry, quick_entry_params)
      return render_validation_error(quick_entry.errors.full_messages.join(" "))
    end

    entry = quick_entry.entry
    render_json({
      id: entry.entryable_id,
      message: quick_entry.message,
      name: entry.name,
      amount: entry.amount.to_s,
      currency: entry.currency,
      date: entry.date,
      account: { id: entry.account_id, name: entry.account.name }
    }, status: :created)
  end

  private
    def quick_entry_params
      params.permit(:amount, :merchant, :text, :notes).to_h.symbolize_keys
    end
end
