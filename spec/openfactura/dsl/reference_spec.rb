# frozen_string_literal: true

RSpec.describe Openfactura::DSL::Reference do
  describe "#to_api_hash" do
    it "converts to the API Referencia format, with TpoDocRef and FolioRef as text" do
      reference = described_class.new(
        line_number: "1", document_type: 33, folio: 106, date: "2026-02-10", code: "3", reason: "Corrige precio",
      )

      expect(reference.to_api_hash).to eq(
        NroLinRef: 1, TpoDocRef: "33", FolioRef: "106", FchRef: "2026-02-10", CodRef: 3, RazonRef: "Corrige precio",
      )
    end

    it "accepts string keys and a Date, and omits the optional code and reason" do
      reference = described_class.new(
        "line_number" => 2, "document_type" => "801", "folio" => "OC-334", "date" => Date.new(2026, 1, 5),
      )

      expect(reference.to_api_hash).to eq(NroLinRef: 2, TpoDocRef: "801", FolioRef: "OC-334", FchRef: "2026-01-05")
    end

    it "truncates the reason to the 90 characters the SII allows" do
      reference = build(:reference, reason: "x" * 95)

      expect(reference.to_api_hash[:RazonRef].length).to eq(90)
    end

    it "raises ValidationError naming every missing required field" do
      reference = described_class.new(line_number: 1, document_type: " ")

      expect { reference.to_api_hash }.to raise_error(Openfactura::ValidationError) { |error|
        expect(error.message).to include("document_type (TpoDocRef)", "folio (FolioRef)", "date (FchRef)")
        expect(error.message).not_to include("line_number")
        expect(error.errors).to eq(reference: [:document_type, :folio, :date])
      }
    end

    it "raises ValidationError when the code is not 1, 2 or 3" do
      [0, 4, "abc", "3a"].each do |code|
        expect { build(:reference, code: code).to_api_hash }.to raise_error(Openfactura::ValidationError) { |error|
          expect(error.message).to include("code (CodRef)", code.inspect)
          expect(error.errors).to eq(reference: [:code])
        }
      end
    end
  end

  describe "#to_h" do
    it "is an alias for #to_api_hash" do
      reference = build(:reference)

      expect(reference.to_h).to eq(reference.to_api_hash)
    end
  end
end
