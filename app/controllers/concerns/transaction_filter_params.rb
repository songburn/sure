# The filters of the transactions page, as its list, its filter menu and its period picker read them.
module TransactionFilterParams
  extend ActiveSupport::Concern

  PERIOD_KEYS = %w[start_date end_date].freeze

  private
    # Permitted search filters from the q param, with blank values and
    # unsupported ai_status / attachment_status / statistics values dropped.
    def search_params
      cleaned_params = params.fetch(:q, {})
              .permit(
                :start_date, :end_date, :search, :amount,
                :amount_operator, :active_accounts_only,
                accounts: [], account_ids: [],
                categories: [], merchants: [], types: [], tags: [], status: [], ai_status: [],
                attachment_status: [], statistics: [], reconcile_status: []
              )
              .to_h
              .compact_blank

      cleaned_params.delete(:amount_operator) unless cleaned_params[:amount].present?

      if cleaned_params[:ai_status]
        cleaned_params[:ai_status] &= Transaction::Search::AI_STATUSES
        cleaned_params.delete(:ai_status) if cleaned_params[:ai_status].empty?
      end

      if cleaned_params[:attachment_status]
        cleaned_params[:attachment_status] &= Transaction::Search::ATTACHMENT_STATUSES
        cleaned_params.delete(:attachment_status) if cleaned_params[:attachment_status].empty?
      end

      if cleaned_params[:statistics]
        cleaned_params[:statistics] &= Transaction::Search::STATISTICS
        cleaned_params.delete(:statistics) if cleaned_params[:statistics].empty?
      end

      cleaned_params
    end

    # A request that names filters but no dates asks for all of them: a trip's
    # link, say. One that names nothing is the page itself, on the current month.
    def requested_period
      dates = search_params.slice(*PERIOD_KEYS)

      if dates.any?
        Transaction::ListPeriod.parse(dates["start_date"], dates["end_date"])
      elsif params.key?(:q) || params[:period] == "all_time"
        Transaction::ListPeriod.all_time
      else
        Transaction::ListPeriod.current_month
      end
    end
end
