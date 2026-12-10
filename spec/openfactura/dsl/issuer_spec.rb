# frozen_string_literal: true

RSpec.describe Openfactura::DSL::Issuer do
  describe "#initialize" do
    it "initializes with standard attributes" do
      issuer = described_class.new(
        rut: "76795561-8",
        business_name: "HAULMER SPA",
        business_activity: "VENTA AL POR MENOR",
        economic_activity_code: "479100",
        address: "ARTURO PRAT 527",
        commune: "Curicó",
        sii_branch_code: "81303347",
        phone: "+56912345678"
      )

      expect(issuer.rut).to eq("76795561-8")
      expect(issuer.business_name).to eq("HAULMER SPA")
      expect(issuer.business_activity).to eq("VENTA AL POR MENOR")
      expect(issuer.economic_activity_code).to eq("479100")
      expect(issuer.address).to eq("ARTURO PRAT 527")
      expect(issuer.commune).to eq("Curicó")
      expect(issuer.sii_branch_code).to eq("81303347")
      expect(issuer.phone).to eq("+56912345678")
    end

    it "accepts string keys" do
      issuer = described_class.new(
        "rut" => "76795561-8",
        "business_name" => "HAULMER SPA",
        "address" => "ARTURO PRAT 527"
      )

      expect(issuer.rut).to eq("76795561-8")
      expect(issuer.business_name).to eq("HAULMER SPA")
    end
  end

  describe "#to_api_hash" do
    it "converts to API format hash" do
      issuer = described_class.new(
        rut: "76795561-8",
        business_name: "HAULMER SPA",
        business_activity: "VENTA AL POR MENOR",
        economic_activity_code: "479100",
        address: "ARTURO PRAT 527",
        commune: "Curicó",
        sii_branch_code: "81303347",
        phone: "+56912345678"
      )

      api_hash = issuer.to_api_hash

      expect(api_hash).to eq({
        RUTEmisor: "76795561-8",
        RznSoc: "HAULMER SPA",
        GiroEmis: "VENTA AL POR MENOR",
        Acteco: "479100",
        DirOrigen: "ARTURO PRAT 527",
        CmnaOrigen: "Curicó",
        CdgSIISucur: "81303347",
        Telefono: "+56912345678"
      })
    end

    it "converts economic_activity_code to string" do
      issuer = described_class.new(
        rut: "76795561-8",
        business_name: "HAULMER SPA",
        business_activity: "VENTA AL POR MENOR",
        economic_activity_code: 479100,
        address: "ARTURO PRAT 527",
        commune: "Curicó"
      )

      api_hash = issuer.to_api_hash

      expect(api_hash[:Acteco]).to eq("479100")
    end

    it "excludes phone when not present" do
      issuer = described_class.new(
        rut: "76795561-8",
        business_name: "HAULMER SPA",
        business_activity: "VENTA AL POR MENOR",
        economic_activity_code: "479100",
        address: "ARTURO PRAT 527",
        commune: "Curicó"
      )

      api_hash = issuer.to_api_hash

      expect(api_hash).not_to have_key(:Telefono)
    end

    it "raises ValidationError when required fields are missing" do
      issuer = described_class.new(
        rut: "76795561-8",
        business_name: "HAULMER SPA"
      )

      expect do
        issuer.to_api_hash
      end.to raise_error(Openfactura::ValidationError) do |error|
        expect(error.message).to include("Issuer validation failed")
        expect(error.message).to include("business_activity")
        expect(error.message).to include("economic_activity_code")
        expect(error.message).to include("address")
        expect(error.message).to include("commune")
        expect(error.errors[:issuer]).to be_an(Array)
      end
    end

    it "raises ValidationError when fields are empty strings" do
      issuer = described_class.new(
        rut: "76795561-8",
        business_name: "HAULMER SPA",
        business_activity: "   ",
        economic_activity_code: "",
        address: "ARTURO PRAT 527",
        commune: "Curicó"
      )

      expect do
        issuer.to_api_hash
      end.to raise_error(Openfactura::ValidationError) do |error|
        expect(error.message).to include("business_activity")
        expect(error.message).to include("economic_activity_code")
      end
    end

    it "validates all required fields are present" do
      issuer = described_class.new(
        rut: "76795561-8",
        business_name: "HAULMER SPA",
        business_activity: "VENTA AL POR MENOR",
        economic_activity_code: "479100",
        address: "ARTURO PRAT 527",
        commune: "Curicó"
      )

      expect do
        issuer.to_api_hash
      end.not_to raise_error
    end

    it "truncates business_name to 100 characters in API format" do
      long_name = "A" * 120 # 120 characters
      issuer = described_class.new(
        rut: "76795561-8",
        business_name: long_name,
        business_activity: "VENTA AL POR MENOR",
        economic_activity_code: "479100",
        address: "ARTURO PRAT 527",
        commune: "Curicó"
      )

      api_hash = issuer.to_api_hash

      expect(api_hash[:RznSoc].length).to eq(100)
      expect(api_hash[:RznSoc]).to eq("A" * 100)
      # Original value should remain unchanged
      expect(issuer.business_name).to eq(long_name)
    end

    it "truncates business_activity to 80 characters in API format" do
      long_activity = "A" * 100 # 100 characters
      issuer = described_class.new(
        rut: "76795561-8",
        business_name: "HAULMER SPA",
        business_activity: long_activity,
        economic_activity_code: "479100",
        address: "ARTURO PRAT 527",
        commune: "Curicó"
      )

      api_hash = issuer.to_api_hash

      expect(api_hash[:GiroEmis].length).to eq(80)
      expect(api_hash[:GiroEmis]).to eq("A" * 80)
      # Original value should remain unchanged
      expect(issuer.business_activity).to eq(long_activity)
    end

    it "names every missing field with its English and SII labels" do
      expect { described_class.new.to_api_hash }.to raise_error(Openfactura::ValidationError) do |error|
        expect(error.message).to include("rut (RUTEmisor)")
        expect(error.message).to include("business_name (RznSoc)")
      end
    end
  end

  describe "#to_h" do
    it "is an alias for #to_api_hash" do
      issuer = described_class.new(
        rut: "76795561-8", business_name: "HAULMER SPA", business_activity: "SERVICIOS",
        economic_activity_code: "726000", address: "ARTURO PRAT 527", commune: "Curicó"
      )
      expect(issuer.to_h).to eq(issuer.to_api_hash)
    end
  end

  # #16: las reglas completas se prueban en receiver_spec; acá, que el emisor también valida.
  describe "rut validation" do
    it "raises ValidationError naming RUTEmisor when the check digit is wrong" do
      expect { build(:issuer, rut: "76795561-9").to_api_hash }.to raise_error(Openfactura::ValidationError) do |error|
        expect(error.message).to include("rut (RUTEmisor) has an invalid check digit (expected 8, got 9)")
        expect(error.errors).to eq(issuer: [:rut])
      end
    end

    it "accepts a valid RUT" do
      expect(build(:issuer, rut: "76795561-8").to_api_hash[:RUTEmisor]).to eq("76795561-8")
    end
  end
end
