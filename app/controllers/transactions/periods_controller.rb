class Transactions::PeriodsController < ApplicationController
  include TransactionFilterParams

  # The picker opened on another year; the page itself draws it for the period shown.
  def show
    year = params[:year].to_i.clamp(1900, Date.current.year)

    render partial: "transactions/periods/picker", locals: {
      period: requested_period,
      filters: search_params.except(*PERIOD_KEYS, "search"),
      year: year,
      tab: params[:tab]
    }
  end
end
