# frozen_string_literal: true

FactoryBot.define do
  # Builds valid Openfactura::DSL::Totals for an affected (afecto) document: 2000 net + 19% IVA.
  # Use `build(:totals)`. tax_rate is included because the API rejects a type 33 without TasaIVA.
  factory :totals, class: "Openfactura::DSL::Totals" do
    total_amount { 2380 }
    net_amount { 2000 }
    tax_amount { 380 }
    tax_rate { "19" }

    initialize_with { new(attributes) }
  end
end
