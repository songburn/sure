# The part of an operation's name worth a rule: a terminal adds the shop's number, the company form
# or the amount to it, and a rule with all that matches this one shop on this one day.
#
#   "Apple Pay - Zabka Z6845 k.2 - 27,13 zł" => "Zabka"
class Rule::ShortName
  PREFIX = /\AApple Pay\s+-\s+/i
  AMOUNT = /\s+-\s+\d[\d\s.,]*\p{L}{0,3}\p{Sc}?\z/
  COMPANY_FORM = /\s+(?:sp\.?\s*z\s*\.?\s*o\.?\s*o\.?|s\.\s?a\.|gmbh|ltd|llc|inc)(?=[\s.,]|\z).*\z/i
  # From the first word with a digit in it, unless the name begins with one.
  NUMBER = /(?<=\S)\s+\S*\d.*\z/
  MIN_LENGTH = 3

  # @return [String] always a part of `name`, so that the rule matches the operation it came from
  def self.of(name)
    [ PREFIX, AMOUNT, COMPANY_FORM, NUMBER ].reduce(name.to_s) do |text, noise|
      shorter = text.sub(noise, "").sub(/[\s\-–,*#]+\z/, "")
      shorter.length < MIN_LENGTH ? text : shorter
    end
  end
end
