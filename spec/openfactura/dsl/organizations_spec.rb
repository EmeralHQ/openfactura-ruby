# frozen_string_literal: true

# Real Client + WebMock (#21): the responses arrive as JSON, so they are parsed with String keys,
# exactly like the API's. A double of Client handed back Symbol-keyed hashes the API never sends.
RSpec.describe Openfactura::DSL::Organizations do
  let(:client) { Openfactura::Client.new(api_key: "test-api-key", environment: :sandbox, max_retries: 0) }
  let(:organizations) { described_class.new(client) }

  def stub_get(path, body, query: nil)
    stub = stub_request(:get, "#{client.base_url}#{path}")
    stub = stub.with(query: query) if query
    stub.with(headers: { "apikey" => "test-api-key" })
      .to_return(status: 200, body: body.to_json, headers: { "Content-Type" => "application/json" })
  end

  let(:organization_body) do
    {
      rut: "76795561-8",
      razonSocial: "HAULMER SPA",
      email: "haulmer1@haulmer.com",
      direccion: "ARTURO PRAT 527",
      comuna: "Curicó",
      cdgSIISucur: "81303347",
      telefono: "+56912345678",
      glosaDescriptiva: "GIRO DESCRIPTIVO",
      actividades: [
        { giro: "SEGUNDO GIRO", codigoActividadEconomica: "620200", actividadPrincipal: false },
        { giro: "VENTA AL POR MENOR", codigoActividadEconomica: "479100", actividadPrincipal: true },
      ],
    }
  end

  describe "#current" do
    it "gets the organization the API key belongs to" do
      stub_get("/v2/dte/organization", organization_body)

      organization = organizations.current

      expect(organization).to be_a(Openfactura::Organization)
      expect(organization.rut).to eq("76795561-8")
      expect(organization.razon_social).to eq("HAULMER SPA")
      expect(organization.email).to eq("haulmer1@haulmer.com")
    end

    it "sends extra_fields as a query parameter" do
      request = stub_get("/v2/dte/organization", organization_body, query: { "extra_fields" => "logo" })

      organizations.current(extra_fields: "logo")

      expect(request).to have_been_requested
    end
  end

  describe "#current_as_issuer" do
    it "builds the Issuer from the primary activity, not the first one" do
      stub_get("/v2/dte/organization", organization_body)

      issuer = organizations.current_as_issuer

      expect(issuer).to be_a(Openfactura::DSL::Issuer)
      expect(issuer.rut).to eq("76795561-8")
      expect(issuer.business_name).to eq("HAULMER SPA")
      expect(issuer.business_activity).to eq("VENTA AL POR MENOR")
      expect(issuer.economic_activity_code).to eq("479100")
      expect(issuer.address).to eq("ARTURO PRAT 527")
      expect(issuer.commune).to eq("Curicó")
      expect(issuer.sii_branch_code).to eq("81303347")
      expect(issuer.phone).to eq("+56912345678")
    end

    it "uses the first activity when none is marked primary" do
      activities = organization_body[:actividades].map { |a| a.merge(actividadPrincipal: false) }
      stub_get("/v2/dte/organization", organization_body.merge(actividades: activities))

      issuer = organizations.current_as_issuer

      expect(issuer.business_activity).to eq("SEGUNDO GIRO")
      expect(issuer.economic_activity_code).to eq("620200")
    end

    it "falls back to glosaDescriptiva when there are no activities" do
      stub_get("/v2/dte/organization", organization_body.merge(actividades: []))

      expect(organizations.current_as_issuer.business_activity).to eq("GIRO DESCRIPTIVO")
    end

    it "passes extra_fields through to the request" do
      request = stub_get("/v2/dte/organization", organization_body, query: { "extra_fields" => "logo" })

      organizations.current_as_issuer(extra_fields: "logo")

      expect(request).to have_been_requested
    end
  end

  describe "#documents" do
    it "returns the API's answer as is, with String keys" do
      stub_get("/v2/dte/organization/document", {
        rut: "76795561-8",
        documentos: [
          { dte: "33", disponible: 100, vencimiento: "2024-12-31" },
          { dte: "39", disponible: 50, vencimiento: "2024-12-31" },
        ],
      })

      result = organizations.documents

      expect(result["rut"]).to eq("76795561-8")
      expect(result["documentos"].map { |d| d["dte"] }).to eq(["33", "39"])
      expect(result["documentos"].first["disponible"]).to eq(100)
    end
  end
end
