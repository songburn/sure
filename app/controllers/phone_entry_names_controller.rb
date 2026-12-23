# Names of past operations that resemble the one being typed on a phone.
class PhoneEntryNamesController < ApplicationController
  LIMIT = 6

  def index
    transactions = Current.family.transactions.merge(Account.accessible_by(Current.user))
    @suggestions = transactions.where.not(entries: { name: filled_in_names }).name_suggestions_for(params[:q], limit: LIMIT)

    render layout: false
  end

  private
    # What an operation without a name is called: nothing worth typing again.
    def filled_in_names
      Current.family.categories.pluck(:name) + LanguagesHelper::SUPPORTED_LOCALES.flat_map { |locale| I18n.t("phone_entries.unnamed", locale: locale).values }
    end
end
