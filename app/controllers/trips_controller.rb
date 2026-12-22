class TripsController < ApplicationController
  include StreamExtensions

  before_action :require_non_guest!, except: %i[index show]
  before_action :set_trip, only: %i[show edit update destroy]

  def index
    @trips = Current.family.trips.includes(:tag, :traveler).newest_first.to_a
    @summaries = @trips.index_with { |trip| Trip::Summary.new(trip, user: Current.user) }
    @breadcrumbs = [ [ t("breadcrumbs.reports"), reports_path ], [ t(".title"), nil ] ]
  end

  def show
    @summary = Trip::Summary.new(@trip, user: Current.user)
    @entries = Current.family.entries
      .where(account_id: Current.family.accounts.accessible_by(Current.user).select(:id))
      .joins("JOIN transactions ON transactions.id = entries.entryable_id AND entries.entryable_type = 'Transaction'")
      .where(excluded: false, transactions: { id: Current.family.transactions.with_any_tag([ @trip.tag_id ]) })
      .preload(:account, entryable: [ :category, :merchant ])
      .reverse_chronological
    @breadcrumbs = [ [ t("breadcrumbs.reports"), reports_path ], [ t("trips.index.title"), trips_path ], [ @trip.name, nil ] ]
  end

  def new
    @trip = Current.family.trips.new(starts_on: Date.current)
  end

  def create
    @trip = Current.family.trips.new(trip_params)

    if @trip.save
      # Spending from the days already behind has to be picked by hand.
      if @trip.starts_on < Date.current
        frame_redirect_to trip_collection_path(@trip)
      else
        frame_redirect_to trip_path(@trip), notice: t(".created")
      end
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @trip.update(trip_params)
      frame_redirect_to trip_path(@trip), notice: t(".updated")
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @trip.destroy_with_tag!
    redirect_to trips_path, notice: t(".deleted")
  end

  private
    def set_trip
      @trip = Current.family.trips.find(params[:id])
    end

    def trip_params
      params.require(:trip).permit(:name, :starts_on, :ends_on, :traveler_id, :currency)
    end
end
