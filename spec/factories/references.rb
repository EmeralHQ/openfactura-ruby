# frozen_string_literal: true

FactoryBot.define do
  # Builds a valid Openfactura::DSL::Reference to a type 33 invoice, correcting its amounts.
  # Use `build(:reference)`, or with a note: `build(:dte, type: 61, references: [build(:reference)])`.
  factory :reference, class: "Openfactura::DSL::Reference" do
    line_number { 1 }
    document_type { 33 }
    folio { 106 }
    date { "2026-02-10" }
    code { Openfactura::DSL::Reference::CORRECT_AMOUNTS }

    initialize_with { new(attributes) }
  end
end
