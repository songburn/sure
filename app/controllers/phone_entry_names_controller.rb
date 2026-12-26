# Names of past operations that resemble the one being typed on a phone.
class PhoneEntryNamesController < ApplicationController
  LIMIT = 6

  def index
    transactions = Current.family.transactions.merge(Account.accessible_by(Current.user))
    @suggestions = transactions.where.not(entries: { name: FilledInNames.new(Current.family).to_a }).name_suggestions_for(params[:q], limit: LIMIT)

    render layout: false
  end
end
