# What a person says about one cycle of a regular payment, in its window: paid, passed over, this
# operation paid it, and none of that after all. The window stays open and shows the outcome, with
# the list behind it brought up to date.
class Bills::PaymentsController < ApplicationController
  include RecurringFeatureGuardable, StreamExtensions

  before_action :ensure_recurring_enabled
  before_action :set_occurrence

  def pay
    manual_payment.pay!
    show_outcome
  end

  def skip
    manual_payment.skip!
    show_outcome
  end

  def undo
    manual_payment.undo!
    show_outcome
  end

  def confirm
    answer_suggestion { |allocation| manual_payment.accept!(allocation, categorize: annotatable?(allocation.entry)) }
  end

  def reject
    answer_suggestion { |allocation| RecurringTransaction::Allocator.new(@occurrence).reject_suggestion!(allocation) }
  end

  private
    def set_occurrence
      @occurrence = Current.family.recurring_occurrences
                           .joins(:recurring_transaction)
                           .merge(RecurringTransaction.accessible_by(Current.user))
                           .find(params[:id])
      @series = @occurrence.recurring_transaction
      raise ActiveRecord::RecordNotFound unless Bills::PaymentWindow.new(@series, user: Current.user).writable?
    end

    def manual_payment
      RecurringTransaction::ManualPayment.new(@occurrence, user: Current.user)
    end

    # The operation may have been answered about already, in another tab or by the matcher.
    def answer_suggestion
      allocation = Bills::NextPayment.suggestions(Current.user).find_by(id: params[:allocation_id], recurring_occurrence_id: @occurrence.id)
      yield allocation if allocation
      show_outcome
    end

    # Linking needs read access to the operation, setting its category the right to annotate it.
    def annotatable?(entry)
      entry.present? && Current.annotatable_entries.exists?(id: entry.id)
    end

    # Any other page the window was opened over is loaded anew, which closes the window: what
    # changed there is not known here.
    def show_outcome
      return redirect_back_or_to(bills_path, status: :see_other) unless request.format.turbo_stream?
      return stream_redirect_back_or_to(bills_path) unless over_list?

      window = Bills::PaymentWindow.new(@series.reload, user: Current.user)
      list = Bills::RegularList.new(Current.user, sort: page_params["sort"])
      render turbo_stream: [
        turbo_stream.replace("payment_menu", partial: "bills/payment_menu", locals: { window: window }),
        turbo_stream.replace("payment_body", partial: "bills/payment_body", locals: { window: window, changed: true }),
        turbo_stream.replace("payments", partial: "bills/payments", locals: { list: list })
      ]
    end

    def over_list?
      page = url_from(request.referer) or return false

      URI(page).path.match?(%r{\A#{Regexp.escape(bills_path)}(/[^/]+)?\z}) && page_params["view"] != "paycheck"
    end

    def page_params
      Rack::Utils.parse_query(URI(request.referer).query)
    end
end
