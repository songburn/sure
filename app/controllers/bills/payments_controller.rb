# What a person says about one cycle of a regular payment, in its window: paid, passed over, this
# operation paid it, and none of that after all. The window stays open and shows the outcome, with
# the list behind it brought up to date.
class Bills::PaymentsController < ApplicationController
  include RecurringFeatureGuardable, StreamExtensions

  before_action :ensure_recurring_enabled
  before_action :set_occurrence

  # Back from picking an operation.
  def show
    show_body body_stream(window)
  end

  # The recorded operations to pick from, in place of the window's body.
  def operations
    search = Bills::OperationSearch.new(@occurrence, user: Current.user, query: params[:q])
    if params.key?(:q)
      show_body turbo_stream.replace("operation_choices", partial: "bills/operation_choices", locals: { search: search })
    else
      # The menu it was asked for in is replaced as well, which closes it.
      show_body menu_stream(window), turbo_stream.replace("payment_body", partial: "bills/operation_picker", locals: { search: search })
    end
  end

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

  def link
    entry = Bills::OperationSearch.new(@occurrence, user: Current.user).find(params[:entry_id])
    manual_payment.link!(entry, categorize: annotatable?(entry)) if entry
    show_outcome(entry)
  rescue RecurringTransaction::Allocator::OverAllocationError
    refuse t("bills.window.pays_already")
  rescue RecurringTransaction::Allocator::MissingRateError
    refuse t("recurring_allocations.missing_rate")
  end

  # Said in the window of the operation.
  def detach
    allocation = @occurrence.allocations.confirmed.where(entry_id: Current.accessible_entries.select(:id)).find_by(id: params[:allocation_id])
    manual_payment.detach!(allocation) if allocation
    show_outcome(allocation&.entry, released: @occurrence)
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
    # @param entry [Entry, nil] the operation spoken of, whose own window may be the open one
    def show_outcome(entry = nil, released: nil)
      return redirect_back_or_to(bills_path, status: :see_other) unless request.format.turbo_stream?
      in_operation = params[:from] == "operation" && entry
      return stream_redirect_back_or_to(bills_path) unless over_list? || in_operation

      @series.reload
      streams = in_operation ? [ operation_stream(entry, released) ] : window_streams
      streams << list_stream if over_list?
      render turbo_stream: streams
    end

    def window
      Bills::PaymentWindow.new(@series, user: Current.user)
    end

    def window_streams
      shown = window
      [ menu_stream(shown), body_stream(shown) ]
    end

    def menu_stream(window)
      turbo_stream.replace("payment_menu", partial: "bills/payment_menu", locals: { window: window })
    end

    def body_stream(window)
      turbo_stream.replace("payment_body", partial: "bills/payment_body", locals: { window: window, changed: true })
    end

    def list_stream
      list = Bills::RegularList.new(Current.user, sort: page_params["sort"])
      turbo_stream.replace("payments", partial: "bills/payments", locals: { list: list })
    end

    def operation_stream(entry, released)
      turbo_stream.replace(helpers.dom_id(entry, :payments), partial: "bills/operation_payments", locals: { entry: entry, released: released })
    end

    def show_body(*streams)
      respond_to do |format|
        format.turbo_stream { render turbo_stream: streams }
        format.html { redirect_to bill_path(@series) }
      end
    end

    # Nothing was changed, so the window stays as it is.
    def refuse(message)
      return redirect_back_or_to(bills_path, alert: message, status: :see_other) unless request.format.turbo_stream?

      flash.now[:alert] = message
      render turbo_stream: flash_notification_stream_items
    end

    def over_list?
      page = url_from(request.referer) or return false

      URI(page).path.match?(%r{\A#{Regexp.escape(bills_path)}(/[^/]+)?\z}) && page_params["view"] != "paycheck"
    end

    def page_params
      Rack::Utils.parse_query(URI(request.referer).query)
    end
end
