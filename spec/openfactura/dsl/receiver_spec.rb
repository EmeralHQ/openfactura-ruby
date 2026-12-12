# frozen_string_literal: true

RSpec.describe Openfactura::DSL::Receiver do
  describe "#initialize" do
    it "initializes with standard attributes" do
      receiver = described_class.new(
        rut: "76430498-5",
        business_name: "HOSTY SPA",
        business_activity: "ACTIVIDADES DE CONSULTORIA",
        contact: "Juan Pérez",
        address: "ARTURO PRAT 527",
        commune: "Curicó"
      )

      expect(receiver.rut).to eq("76430498-5")
      expect(receiver.business_name).to eq("HOSTY SPA")
      expect(receiver.business_activity).to eq("ACTIVIDADES DE CONSULTORIA")
      expect(receiver.contact).to eq("Juan Pérez")
      expect(receiver.address).to eq("ARTURO PRAT 527")
      expect(receiver.commune).to eq("Curicó")
    end

    it "accepts string keys" do
      receiver = described_class.new(
        "rut" => "76430498-5",
        "business_name" => "HOSTY SPA",
        "address" => "ARTURO PRAT 527"
      )

      expect(receiver.rut).to eq("76430498-5")
      expect(receiver.business_name).to eq("HOSTY SPA")
    end
  end

  describe "#to_api_hash" do
    it "converts to API format hash" do
      receiver = described_class.new(
        rut: "76430498-5",
        business_name: "HOSTY SPA",
        business_activity: "ACTIVIDADES DE CONSULTORIA",
        contact: "Juan Pérez",
        address: "ARTURO PRAT 527",
        commune: "Curicó"
      )

      api_hash = receiver.to_api_hash

      expect(api_hash).to eq({
        RUTRecep: "76430498-5",
        RznSocRecep: "HOSTY SPA",
        GiroRecep: "ACTIVIDADES DE CONSULTORIA",
        Contacto: "Juan Pérez",
        DirRecep: "ARTURO PRAT 527",
        CmnaRecep: "Curicó"
      })
    end

    it "raises ValidationError when required fields are missing" do
      receiver = described_class.new(
        rut: "76430498-5",
        business_name: "HOSTY SPA"
      )

      expect do
        receiver.to_api_hash
      end.to raise_error(Openfactura::ValidationError) do |error|
        expect(error.message).to include("Receiver validation failed")
        expect(error.message).to include("business_activity")
        expect(error.message).not_to include("contact")
        expect(error.message).to include("address")
        expect(error.message).to include("commune")
        expect(error.errors[:receiver]).to be_an(Array)
      end
    end

    it "raises ValidationError when fields are empty strings" do
      receiver = described_class.new(
        rut: "76430498-5",
        business_name: "HOSTY SPA",
        business_activity: "   ",
        contact: "",
        address: "ARTURO PRAT 527",
        commune: "Curicó"
      )

      expect do
        receiver.to_api_hash
      end.to raise_error(Openfactura::ValidationError) do |error|
        expect(error.message).to include("business_activity")
        expect(error.errors[:receiver]).to eq([:business_activity])
      end
    end

    it "omits Contacto when contact is nil or blank, since the SII makes it optional" do
      attributes = {
        rut: "76430498-5", business_name: "HOSTY SPA", business_activity: "CONSULTORIA",
        address: "ARTURO PRAT 527", commune: "Curicó",
      }

      [nil, "", "   "].each do |contact|
        expect(described_class.new(attributes.merge(contact: contact)).to_api_hash).not_to have_key(:Contacto)
      end
    end

    it "truncates contact to the 80 characters the SII allows" do
      receiver = described_class.new(
        rut: "76430498-5", business_name: "HOSTY SPA", business_activity: "CONSULTORIA",
        contact: "x" * 85, address: "ARTURO PRAT 527", commune: "Curicó",
      )

      expect(receiver.to_api_hash[:Contacto]).to eq("x" * 80)
    end

    it "validates all required fields are present" do
      receiver = described_class.new(
        rut: "76430498-5",
        business_name: "HOSTY SPA",
        business_activity: "ACTIVIDADES DE CONSULTORIA",
        contact: "Juan Pérez",
        address: "ARTURO PRAT 527",
        commune: "Curicó"
      )

      expect do
        receiver.to_api_hash
      end.not_to raise_error
    end

    it "truncates business_name to 100 characters in API format" do
      long_name = "A" * 120 # 120 characters
      receiver = described_class.new(
        rut: "76430498-5",
        business_name: long_name,
        business_activity: "ACTIVIDADES DE CONSULTORIA",
        contact: "Juan Pérez",
        address: "ARTURO PRAT 527",
        commune: "Curicó"
      )

      api_hash = receiver.to_api_hash

      expect(api_hash[:RznSocRecep].length).to eq(100)
      expect(api_hash[:RznSocRecep]).to eq("A" * 100)
      # Original value should remain unchanged
      expect(receiver.business_name).to eq(long_name)
    end

    it "truncates business_activity to 40 characters in API format" do
      long_activity = "A" * 50 # 50 characters
      receiver = described_class.new(
        rut: "76430498-5",
        business_name: "HOSTY SPA",
        business_activity: long_activity,
        contact: "Juan Pérez",
        address: "ARTURO PRAT 527",
        commune: "Curicó"
      )

      api_hash = receiver.to_api_hash

      expect(api_hash[:GiroRecep].length).to eq(40)
      expect(api_hash[:GiroRecep]).to eq("A" * 40)
      # Original value should remain unchanged
      expect(receiver.business_activity).to eq(long_activity)
    end

    it "names every missing field with its English and SII labels" do
      expect { described_class.new.to_api_hash }.to raise_error(Openfactura::ValidationError) do |error|
        expect(error.message).to include("rut (RUTRecep)")
        expect(error.message).to include("business_name (RznSocRecep)")
      end
    end
  end

  describe "#to_h" do
    it "is an alias for #to_api_hash" do
      attrs = {
        rut: "76430498-5", business_name: "HOSTY SPA", business_activity: "CONSULTORIA",
        contact: "Juan", address: "ARTURO PRAT 527", commune: "Curicó"
      }
      receiver = described_class.new(attrs)
      expect(receiver.to_h).to eq(receiver.to_api_hash)
    end
  end

  # #16: un RUT inválido viajaba al SII y fallaba allá con un error opaco. Los DV esperados se
  # calcularon por módulo 11 fuera de la implementación.
  describe "rut validation" do
    def receiver_with(rut)
      build(:receiver, rut: rut)
    end

    it "raises ValidationError with the expected check digit when it is wrong" do
      expect { receiver_with("11111111-2").to_api_hash }.to raise_error(Openfactura::ValidationError) do |error|
        expect(error.message).to include("rut (RUTRecep) has an invalid check digit (expected 1, got 2)")
        expect(error.errors).to eq(receiver: [:rut])
      end
    end

    it "accepts valid RUTs, including the export RUT 55555555-5 and both cases of K" do
      ["76430498-5", "55555555-5", "10000004-0", "10000013-K", "10000013-k"].each do |rut|
        expect(receiver_with(rut).to_api_hash[:RUTRecep]).to eq(rut)
      end
    end

    it "enforces the 100.000 to 99.000.000 body range at both edges" do
      expect(receiver_with("100000-4").to_api_hash[:RUTRecep]).to eq("100000-4")
      expect(receiver_with("99000000-K").to_api_hash[:RUTRecep]).to eq("99000000-K")

      ["99999-7", "99000001-8", "1-9"].each do |rut|
        expect { receiver_with(rut).to_api_hash }
          .to raise_error(Openfactura::ValidationError, /out of range/), "expected #{rut} to be out of range"
      end
    end

    it "rejects a RUT without the body-hyphen-check-digit format" do
      ["76.430.498-5", "764304985", "76430498-X", "76430498 -5", "-5"].each do |rut|
        expect { receiver_with(rut).to_api_hash }
          .to raise_error(Openfactura::ValidationError, /without dots/), "expected #{rut.inspect} to be rejected"
      end
    end
  end
end
