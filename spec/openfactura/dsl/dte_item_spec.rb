# frozen_string_literal: true

require "openfactura"
require "bigdecimal"

RSpec.describe Openfactura::DSL::DteItem do
  describe "#initialize" do
    it "initializes with standard attributes" do
      item = described_class.new(
        line_number: 1,
        name: "Producto A",
        quantity: 2,
        price: 1000,
        amount: 2000,
        description: "Descripción del producto",
        exempt: false
      )

      expect(item.line_number).to eq(1)
      expect(item.name).to eq("Producto A")
      expect(item.quantity).to eq(2)
      expect(item.price).to eq(1000)
      expect(item.amount).to eq(2000)
      expect(item.description).to eq("Descripción del producto")
      expect(item.exempt).to eq(false)
    end

    it "accepts string keys" do
      item = described_class.new(
        "line_number" => 1,
        "name" => "Producto",
        "quantity" => 1,
        "price" => 2000,
        "amount" => 2000
      )

      expect(item.line_number).to eq(1)
      expect(item.name).to eq("Producto")
    end
  end

  describe "#to_api_hash" do
    it "converts to API format hash" do
      item = described_class.new(
        line_number: 1,
        name: "Producto",
        quantity: 1,
        price: 2000,
        amount: 2000
      )

      api_hash = item.to_api_hash

      expect(api_hash).to eq({
        NroLinDet: 1,
        NmbItem: "Producto",
        QtyItem: 1,
        PrcItem: 2000,
        MontoItem: 2000
      })
    end

    it "includes description when present" do
      item = described_class.new(
        line_number: 1,
        name: "Producto",
        quantity: 1,
        price: 2000,
        amount: 2000,
        description: "Descripción"
      )

      api_hash = item.to_api_hash

      expect(api_hash[:DscItem]).to eq("Descripción")
    end

    it "includes IndExe when exempt is true" do
      item = described_class.new(
        line_number: 1,
        name: "Producto",
        quantity: 1,
        price: 2000,
        amount: 2000,
        exempt: true
      )

      api_hash = item.to_api_hash

      expect(api_hash[:IndExe]).to eq(1)
    end

    it "excludes IndExe when exempt is false or nil" do
      item = described_class.new(
        line_number: 1,
        name: "Producto",
        quantity: 1,
        price: 2000,
        amount: 2000,
        exempt: false
      )

      api_hash = item.to_api_hash

      expect(api_hash).not_to have_key(:IndExe)
    end

    it "raises ValidationError when required fields are missing" do
      item = described_class.new(
        line_number: 1,
        name: "Producto"
        # Missing: quantity, price, amount
      )

      expect do
        item.to_api_hash
      end.to raise_error(Openfactura::ValidationError) do |error|
        expect(error.message).to include("DteItem validation failed")
        expect(error.message).to include("quantity")
        expect(error.message).to include("price")
        expect(error.message).to include("amount")
        expect(error.errors[:dte_item]).to be_an(Array)
      end
    end

    it "raises ValidationError when fields are nil" do
      item = described_class.new(
        line_number: nil,
        name: "Producto",
        quantity: 1,
        price: 2000,
        amount: 2000
      )

      expect do
        item.to_api_hash
      end.to raise_error(Openfactura::ValidationError) do |error|
        expect(error.message).to include("line_number")
      end
    end

    it "raises ValidationError when name is empty string" do
      item = described_class.new(
        line_number: 1,
        name: "",
        quantity: 1,
        price: 2000,
        amount: 2000
      )

      expect do
        item.to_api_hash
      end.to raise_error(Openfactura::ValidationError) do |error|
        expect(error.message).to include("name")
      end
    end

    it "allows zero as valid value for numeric fields" do
      item = described_class.new(
        line_number: 1,
        name: "Producto",
        quantity: 0,
        price: 0,
        amount: 0
      )

      expect do
        api_hash = item.to_api_hash
        expect(api_hash[:QtyItem]).to eq(0)
        expect(api_hash[:PrcItem]).to eq(0)
        expect(api_hash[:MontoItem]).to eq(0)
      end.not_to raise_error
    end

    it "validates all required fields are present" do
      item = described_class.new(
        line_number: 1,
        name: "Producto",
        quantity: 1,
        price: 2000,
        amount: 2000
      )

      expect do
        item.to_api_hash
      end.not_to raise_error
    end
  end

  # #15: to_i/to_f convertían un monto no numérico en 0 y se emitía un DTE por $0 sin aviso.
  describe "amount validation" do
    let(:valid) { { line_number: 1, name: "Producto", quantity: 1, price: 1000, amount: 1000 } }

    { quantity: "QtyItem", price: "PrcItem", amount: "MontoItem" }.each do |field, api_key|
      it "raises ValidationError naming #{field} and the value when it is not numeric" do
        item = described_class.new(valid.merge(field => "abc"))

        expect { item.to_api_hash }.to raise_error(Openfactura::ValidationError) do |error|
          expect(error.message).to include(%(#{field} (#{api_key}) is not numeric: "abc"))
          expect(error.errors).to eq(dte_item: [field])
        end
      end
    end

    it "rejects strings that to_i or to_f would silently truncate or misread" do
      ["12abc", "1e3", "1.000,50", "", " ", Float::NAN, Float::INFINITY, Complex(1, 1)].each do |value|
        expect { described_class.new(valid.merge(amount: value)).to_api_hash }
          .to raise_error(Openfactura::ValidationError), "expected #{value.inspect} to be rejected"
      end
    end

    it "accepts numeric strings, decimals, BigDecimal and zero" do
      item = described_class.new(valid.merge(quantity: "1.5", price: BigDecimal("48297.9"), amount: "0"))

      expect(item.to_api_hash).to include(QtyItem: 1.5, PrcItem: 48297.9, MontoItem: 0)
    end

    it "lists every invalid field at once" do
      item = described_class.new(valid.merge(price: "x", amount: "y"))

      expect { item.to_api_hash }.to raise_error(Openfactura::ValidationError) do |error|
        expect(error.errors).to eq(dte_item: [:price, :amount])
        expect(error.message).to include("price (PrcItem)", "amount (MontoItem)")
      end
    end
  end

  # #65: QtyItem y PrcItem se redondeaban a 2 decimales y el SII y la API admiten 6.
  # #64: MontoItem se truncaba con to_i.
  describe "amounts are sent as given" do
    let(:valid) { { line_number: 1, name: "Producto", quantity: 1, price: 1000, amount: 1000 } }

    it "sends quantity and price with the six decimals the SII admits" do
      item = described_class.new(valid.merge(quantity: 1.234567, price: "1000.123456", amount: 1235))

      expect(item.to_api_hash).to include(QtyItem: 1.234567, PrcItem: 1000.123456, MontoItem: 1235)
    end

    # Rounded to 2 decimals these went out as 0.0 and 0.01, nothing and twice the quantity.
    it "does not round a small quantity to zero or to twice its value" do
      expect(described_class.new(valid.merge(quantity: 0.004)).to_api_hash).to include(QtyItem: 0.004)
      expect(described_class.new(valid.merge(quantity: 0.005)).to_api_hash).to include(QtyItem: 0.005)
      expect(described_class.new(valid.merge(quantity: "0.000001")).to_api_hash).to include(QtyItem: 0.000001)
    end

    { quantity: "QtyItem", price: "PrcItem" }.each do |field, api_key|
      it "raises ValidationError when #{field} has more than six decimals, instead of rounding it" do
        item = described_class.new(valid.merge(field => 1.2345678))

        expect { item.to_api_hash }.to raise_error(Openfactura::ValidationError) do |error|
          expect(error.message).to eq("DteItem validation failed: #{field} (#{api_key}) has more than 6 decimals: 1.2345678")
          expect(error.errors).to eq(dte_item: [field])
        end
      end
    end

    # 0.1 + 0.2 is 0.30000000000000004 as a Float.
    it "rejects a seventh decimal however it is written, Float arithmetic included" do
      ["0.0000001", 0.1 + 0.2, BigDecimal("1.0000005"), Rational(1, 3)].each do |value|
        expect { described_class.new(valid.merge(price: value)).to_api_hash }
          .to raise_error(Openfactura::ValidationError, /has more than 6 decimals/), "expected #{value.inspect} to be rejected"
      end
    end

    it "raises ValidationError when amount has decimals, instead of truncating it" do
      item = described_class.new(valid.merge(price: 2000.9, amount: 2000.9))

      expect { item.to_api_hash }.to raise_error(Openfactura::ValidationError) do |error|
        expect(error.message).to eq("DteItem validation failed: amount (MontoItem) must be a whole number: 2000.9")
        expect(error.errors).to eq(dte_item: [:amount])
      end
    end

    it "accepts a whole amount written with a decimal point" do
      expect(described_class.new(valid.merge(amount: "2000.0")).to_api_hash).to include(MontoItem: 2000)
    end

    # The SII admits 12 digits and 6 decimals, but the API keeps 14 significant digits: it emitted
    # 123456789.123456 as 123456789.12346 and 12345678.123456 intact (sandbox, 2026-12-13).
    { quantity: "QtyItem", price: "PrcItem" }.each do |field, api_key|
      it "rejects a #{field} with more than the 14 significant digits the API keeps" do
        item = described_class.new(valid.merge(field => 123_456_789.123456))

        expect { item.to_api_hash }.to raise_error(
          Openfactura::ValidationError,
          "DteItem validation failed: #{field} (#{api_key}) has more than 14 significant digits: 123456789.123456",
        )
      end
    end

    it "accepts 14 significant digits, and trailing zeros do not count" do
      item = described_class.new(valid.merge(quantity: "12345678.123456", price: 100_000_000_000_000_000))

      expect(item.to_api_hash).to include(QtyItem: 12_345_678.123456, PrcItem: 1.0e17)
    end

    it "lists a quantity with too many decimals and an amount with decimals at once" do
      item = described_class.new(valid.merge(quantity: 1.2345678, amount: 1000.5))

      expect { item.to_api_hash }.to raise_error(Openfactura::ValidationError) do |error|
        expect(error.errors).to eq(dte_item: [:quantity, :amount])
      end
    end
  end

  describe "#to_h" do
    it "is an alias for #to_api_hash" do
      item = described_class.new(line_number: 1, name: "Producto", quantity: 1, price: 2000, amount: 2000)
      expect(item.to_h).to eq(item.to_api_hash)
    end
  end
end
