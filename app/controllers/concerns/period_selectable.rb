# The period of a page with a chart, as Reports has it: ?period_type= and, for any but the current
# period, ?start_date=. The kind picked last is remembered. Draw it with period_selections/*.
#
# Include it after whatever decides who may see the page: the picker's own request is answered here.
module PeriodSelectable
  extend ActiveSupport::Concern

  PICKER_FRAME = "period_selection_picker"
  PARAMS = %w[period_type start_date end_date period picker_date].freeze

  included do
    before_action :set_period_selection, only: :show, if: :period_selectable?
    before_action :render_period_picker, only: :show, if: -> { @period_selection && turbo_frame_request_id == PICKER_FRAME }
  end

  private
    def period_selectable? = true

    def set_period_selection
      @period_selection = PeriodSelection.new(
        requested_period_type,
        start_date: period_date_param(:start_date),
        end_date: period_date_param(:end_date),
        history_start: method(:period_history_start)
      )
      PeriodSelection.remember(Current.user, @period_selection.type) if params[:period_type].present?
      @period = @period_selection.period
    end

    # Dates without a kind come from a range dragged on a chart; ?period= from links made before.
    def requested_period_type
      if params[:period_type].present?
        PeriodSelection.type_from(params[:period_type]) || PeriodSelection::DEFAULT_TYPE
      elsif period_date_param(:start_date) && period_date_param(:end_date)
        :custom
      elsif params[:period].present?
        PeriodSelection.from_period_key(params[:period])
      else
        PeriodSelection.remembered_type(Current.user)
      end
    end

    # The picker turned to another year. Everything else in the address stays as it was.
    def render_period_picker
      render partial: "period_selections/picker", locals: {
        selection: @period_selection,
        shown: period_date_param(:picker_date) || @period_selection.start_date,
        url: request.path,
        extra_params: request.query_parameters.except(*PARAMS)
      }
    end

    # The first day the page has anything to show, for "all time". nil: the family's own first day.
    def period_history_start
    end

    def period_date_param(name)
      Date.iso8601(params[name].to_s)
    rescue Date::Error
      nil
    end
end
