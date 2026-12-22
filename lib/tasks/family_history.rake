# One-off correction of an imported history: family/deploy/README.md, "Correcting the history".
# The plan is read from standard input, so the private file never has to be in the container.
namespace :family_history do
  desc "Show what the correction plan on standard input would change, saving nothing"
  task preview: :environment do
    puts history_correction.preview
    puts "", I18n.t("family_history_correction.nothing_saved", locale: history_correction.family.locale)
  end

  desc "Carry out the correction plan on standard input"
  task apply: :environment do
    puts history_correction.apply!
    puts "", I18n.t("family_history_correction.saved", locale: history_correction.family.locale)
  end

  def history_correction
    @history_correction ||= begin
      families = ENV["FAMILY_ID"].present? ? Family.where(id: ENV["FAMILY_ID"]) : Family.all
      abort "Expected one family, found #{families.count}: set FAMILY_ID" unless families.one?

      Family::HistoryCorrection.new(families.first, JSON.parse($stdin.read))
    end
  end
end
