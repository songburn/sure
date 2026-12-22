class Trip::CollectionsController < ApplicationController
  before_action :require_non_guest!
  before_action :set_collection

  def show
    @breadcrumbs = [ [ t("trips.index.title"), trips_path ], [ @trip.name, trip_path(@trip) ], [ t(".title"), nil ] ]
  end

  def update
    @collection.update!(Array(params[:entry_ids]).compact_blank)
    redirect_to trip_path(@trip), notice: t(".updated")
  end

  private
    def set_collection
      @trip = Current.family.trips.find(params[:trip_id])
      @collection = Trip::Collection.new(@trip, user: Current.user)
    end
end
