require "test_helper"

class Rule::ShortNameTest < ActiveSupport::TestCase
  test "leaves out what the terminal adds to the shop" do
    {
      "Zabka Z6845 k.2" => "Zabka",
      "Apple Pay - Zabka Z6845 k.2 - 27,13 zł" => "Zabka",
      "Kaufland 4564" => "Kaufland",
      "Car Park Sp. Z O.o." => "Car Park",
      "Pita Bros sp z.o.o - 100,00 zł" => "Pita Bros",
      "Netflix.com" => "Netflix.com",
      "Обед с коллегами" => "Обед с коллегами"
    }.each { |name, short| assert_equal short, Rule::ShortName.of(name) }
  end

  test "keeps a name that is a number or would be too short" do
    [ "7 Eleven", "H2O", "BP 123", "123", "" ].each { |name| assert_equal name, Rule::ShortName.of(name) }
    assert_equal "147 Break Fort Wola", Rule::ShortName.of("147 Break Fort Wola")
  end

  test "is always a part of the name" do
    [ "Zabka Z6845  k.2", "A  -  B 12", "Shop, 5" ].each { |name| assert_includes name, Rule::ShortName.of(name) }
  end
end
