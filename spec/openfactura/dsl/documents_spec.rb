# frozen_string_literal: true

require "base64"

# Real Client + WebMock (#21): every spec asserts the JSON and headers that actually travel, and
# answers with bodies shaped like the API's, parsed with String keys. A double of Client accepted
# any body and handed back Symbol-keyed hashes the API never sends, so it could not catch a
# serialization or parsing bug.
RSpec.describe Openfactura::DSL::Documents do
  let(:client) { Openfactura::Client.new(api_key: "test-api-key", environment: :sandbox, max_retries: 0) }
  let(:documents) { described_class.new(client) }
  let(:emit_url) { "#{client.base_url}/v2/dte/document" }

  # The requests the stubbed POST received, so a spec can read the body and headers it was sent.
  let(:sent) { [] }

  def stub_emit(body = { TOKEN: "test-token-123" })
    stub_request(:post, emit_url).with(headers: { "apikey" => "test-api-key" }).to_return do |request|
      sent << request
      { status: 200, body: body.to_json, headers: { "Content-Type" => "application/json" } }
    end
  end

  def sent_body
    JSON.parse(sent.last.body)
  end

  let(:receiver) do
    Openfactura::DSL::Receiver.new(
      rut: "76430498-5",
      business_name: "HOSTY SPA",
      business_activity: "ACTIVIDADES DE CONSULTORIA",
      contact: "Juan Pérez",
      address: "ARTURO PRAT 527",
      commune: "Curicó"
    )
  end

  let(:issuer) do
    Openfactura::DSL::Issuer.new(
      rut: "76795561-8",
      business_name: "HAULMER SPA",
      business_activity: "VENTA AL POR MENOR",
      economic_activity_code: "479100",
      address: "ARTURO PRAT 527",
      commune: "Curicó",
      sii_branch_code: "81303347"
    )
  end

  let(:item) do
    Openfactura::DSL::DteItem.new(
      line_number: 1,
      name: "Producto",
      quantity: 1,
      price: 2000,
      amount: 2000
    )
  end

  let(:totals) do
    Openfactura::DSL::Totals.new(
      total_amount: 2380,
      tax_rate: "19"
    )
  end

  let(:dte) do
    Openfactura::DSL::Dte.new(
      type: 33,
      receiver: receiver,
      items: [item],
      totals: totals
    )
  end

  describe "#emit" do
    context "with valid DTE and issuer" do
      it "posts the DTE in the API's format and maps the answer" do
        stub_emit({ TOKEN: "test-token-123", FOLIO: 12345, PDF: "base64pdfcontent", XML: "base64xmlcontent" })

        response = documents.emit(dte: dte, issuer: issuer, response: ["PDF", "XML", "FOLIO", "TOKEN"])

        expect(sent_body["response"]).to eq(["PDF", "XML", "FOLIO", "TOKEN"])
        expect(sent_body.dig("dte", "Encabezado", "IdDoc", "TipoDTE")).to eq(33)
        expect(sent_body.dig("dte", "Encabezado", "Emisor", "RUTEmisor")).to eq("76795561-8")
        expect(sent_body.dig("dte", "Encabezado", "Receptor", "RUTRecep")).to eq("76430498-5")
        expect(sent_body.dig("dte", "Detalle", 0, "MontoItem")).to eq(2000)
        expect(sent.last.headers["Content-Type"]).to eq("application/json")

        expect(response).to be_a(Openfactura::DocumentResponse)
        expect(response.token).to eq("test-token-123")
        expect(response.folio).to eq(12345)
        expect(response.pdf).to eq("base64pdfcontent")
        expect(response.xml).to eq("base64xmlcontent")
      end

      it "asks only for the TOKEN by default" do
        stub_emit

        documents.emit(dte: dte, issuer: issuer)

        expect(sent_body["response"]).to eq(["TOKEN"])
      end

      it "generates an Idempotency-Key when none is given and returns it" do
        allow(SecureRandom).to receive(:uuid).and_return("generated-uuid-123")
        stub_emit

        response = documents.emit(dte: dte, issuer: issuer)

        expect(sent.last.headers["Idempotency-Key"]).to eq("generated-uuid-123")
        expect(response.idempotency_key).to eq("generated-uuid-123")
      end

      it "sends the Idempotency-Key it is given" do
        stub_emit

        response = documents.emit(dte: dte, issuer: issuer, idempotency_key: "my-custom-key-12345")

        expect(sent.last.headers["Idempotency-Key"]).to eq("my-custom-key-12345")
        expect(response.idempotency_key).to eq("my-custom-key-12345")
      end

      it "sends custom, ivaExceptional and sendEmail under the API's keys" do
        stub_emit
        custom = { informationNote: "Nota informativa", paymentNote: "Pago a 30 días" }
        send_email = { to: "cliente@example.com", subject: "Su factura electrónica" }

        documents.emit(dte: dte, issuer: issuer, custom: custom, iva_exceptional: ["ARTESANO"], send_email: send_email)

        expect(sent_body["custom"]).to eq("informationNote" => "Nota informativa", "paymentNote" => "Pago a 30 días")
        expect(sent_body["ivaExceptional"]).to eq(["ARTESANO"])
        expect(sent_body["sendEmail"]).to eq("to" => "cliente@example.com", "subject" => "Su factura electrónica")
      end

      it "leaves the optional sections out when they are not given" do
        stub_emit

        documents.emit(dte: dte, issuer: issuer)

        expect(sent_body.keys).to contain_exactly("dte", "response")
      end

      it "sets the issuer on a DTE that has none" do
        stub_emit

        documents.emit(dte: dte, issuer: issuer)

        expect(dte.issuer).to eq(issuer)
      end
    end

    context "with invalid arguments" do
      it "raises ArgumentError if dte is not a Dte object" do
        expect do
          documents.emit(dte: {}, issuer: issuer)
        end.to raise_error(ArgumentError, "dte must be a Dte object")
      end

      it "raises ArgumentError if issuer is not an Issuer object" do
        expect do
          documents.emit(dte: dte, issuer: {})
        end.to raise_error(ArgumentError, "issuer must be an Issuer object")
      end
    end

    # The OF-xx error path (DocumentError, its hierarchy, OF-06 token, plain ApiError) is covered
    # through the real client in documents_error_path_spec.rb.

    describe "receiver validation" do
      it "raises ValidationError before sending request when receiver is missing required fields" do
        issuer = Openfactura::DSL::Issuer.new(
          rut: "76795561-8",
          business_name: "HAULMER SPA",
          business_activity: "VENTA AL POR MENOR",
          economic_activity_code: "479100",
          address: "ARTURO PRAT 527",
          commune: "Curicó"
        )

        # Create receiver with missing required fields
        receiver = Openfactura::DSL::Receiver.new(
          rut: "76430498-5",
          business_name: "HOSTY SPA"
          # Missing: business_activity, address, commune (contact is optional)
        )

        dte = Openfactura::DSL::Dte.new(
          type: 33,
          receiver: receiver,
          items: [
            Openfactura::DSL::DteItem.new(
              line_number: 1,
              name: "Test",
              quantity: 1,
              price: 1000,
              amount: 1000
            )
          ],
          totals: Openfactura::DSL::Totals.new(
            total_amount: 1190,
            tax_rate: "19"
          )
        )

        expect do
          documents.emit(dte: dte, issuer: issuer)
        end.to raise_error(Openfactura::ValidationError) do |error|
          expect(error.message).to include("Receiver validation failed")
          expect(error.message).to include("business_activity")
          expect(error.message).not_to include("contact")
          expect(error.message).to include("address")
          expect(error.message).to include("commune")
          expect(error.errors[:receiver]).to be_an(Array)
        end
      end

      it "raises ValidationError before sending request when totals is missing required fields" do
        issuer = Openfactura::DSL::Issuer.new(
          rut: "76795561-8",
          business_name: "HAULMER SPA",
          business_activity: "VENTA AL POR MENOR",
          economic_activity_code: "479100",
          address: "ARTURO PRAT 527",
          commune: "Curicó"
        )

        receiver = Openfactura::DSL::Receiver.new(
          rut: "76430498-5",
          business_name: "HOSTY SPA",
          business_activity: "ACTIVIDADES DE CONSULTORIA",
          contact: "Juan Pérez",
          address: "ARTURO PRAT 527",
          commune: "Curicó"
        )

        # Create totals with missing required field total_amount
        totals = Openfactura::DSL::Totals.new(
          # Missing: total_amount
        )

        dte = Openfactura::DSL::Dte.new(
          type: 33,
          receiver: receiver,
          items: [
            Openfactura::DSL::DteItem.new(
              line_number: 1,
              name: "Test",
              quantity: 1,
              price: 1000,
              amount: 1000
            )
          ],
          totals: totals
        )

        expect do
          documents.emit(dte: dte, issuer: issuer)
        end.to raise_error(Openfactura::ValidationError) do |error|
          expect(error.message).to include("Totals validation failed")
          expect(error.message).to include("total_amount")
          expect(error.message).to include("MntTotal")
          expect(error.errors[:totals]).to be_an(Array)
        end
      end

      it "raises ValidationError before sending request when issuer is missing required fields" do
        receiver = Openfactura::DSL::Receiver.new(
          rut: "76430498-5",
          business_name: "HOSTY SPA",
          business_activity: "ACTIVIDADES DE CONSULTORIA",
          contact: "Juan Pérez",
          address: "ARTURO PRAT 527",
          commune: "Curicó"
        )

        # Create issuer with missing required fields
        issuer = Openfactura::DSL::Issuer.new(
          rut: "76795561-8",
          business_name: "HAULMER SPA"
          # Missing: business_activity, economic_activity_code, address, commune
        )

        dte = Openfactura::DSL::Dte.new(
          type: 33,
          receiver: receiver,
          items: [
            Openfactura::DSL::DteItem.new(
              line_number: 1,
              name: "Test",
              quantity: 1,
              price: 1000,
              amount: 1000
            )
          ],
          totals: Openfactura::DSL::Totals.new(
            total_amount: 1190,
            tax_rate: "19"
          ),
          issuer: issuer
        )

        expect do
          documents.emit(dte: dte, issuer: issuer)
        end.to raise_error(Openfactura::ValidationError) do |error|
          expect(error.message).to include("Issuer validation failed")
          expect(error.message).to include("business_activity")
          expect(error.message).to include("economic_activity_code")
          expect(error.message).to include("address")
          expect(error.message).to include("commune")
          expect(error.errors[:issuer]).to be_an(Array)
        end
      end

      it "raises ValidationError before sending request when item is missing required fields" do
        issuer = Openfactura::DSL::Issuer.new(
          rut: "76795561-8",
          business_name: "HAULMER SPA",
          business_activity: "VENTA AL POR MENOR",
          economic_activity_code: "479100",
          address: "ARTURO PRAT 527",
          commune: "Curicó"
        )

        receiver = Openfactura::DSL::Receiver.new(
          rut: "76430498-5",
          business_name: "HOSTY SPA",
          business_activity: "ACTIVIDADES DE CONSULTORIA",
          contact: "Juan Pérez",
          address: "ARTURO PRAT 527",
          commune: "Curicó"
        )

        # Create item with missing required fields
        item = Openfactura::DSL::DteItem.new(
          line_number: 1,
          name: "Producto"
          # Missing: quantity, price, amount
        )

        dte = Openfactura::DSL::Dte.new(
          type: 33,
          receiver: receiver,
          items: [item],
          totals: Openfactura::DSL::Totals.new(
            total_amount: 1190,
            tax_rate: "19"
          )
        )

        expect do
          documents.emit(dte: dte, issuer: issuer)
        end.to raise_error(Openfactura::ValidationError) do |error|
          expect(error.message).to include("DteItem validation failed")
          expect(error.message).to include("quantity")
          expect(error.message).to include("price")
          expect(error.message).to include("amount")
          expect(error.errors[:dte_item]).to be_an(Array)
        end
      end
    end
  end

  describe "#find_by_token" do
    let(:token) { "dummy-token" }

    def stub_query(value, body)
      stub_request(:get, "#{client.base_url}/v2/dte/document/#{token}/#{value}")
        .with(headers: { "apikey" => "test-api-key" })
        .to_return(status: 200, body: body.to_json, headers: { "Content-Type" => "application/json" })
    end

    # Regresión de #47/#48: la API anida el DTE en "json", con claves SII y números como String.
    it "maps the DTE of a json query" do
      stub_query("json", {
        json: { Encabezado: { IdDoc: { TipoDTE: "33", Folio: "4321" }, Totales: { MntTotal: "1190" } } },
        token: token,
        FchRecepSII: "",
        FchRecepOF: "2026-01-15 10:00:00.0000",
      })

      response = documents.find_by_token(token: token, value: "json")

      expect(response).to be_a(Openfactura::DocumentQueryResponse)
      expect(response.query_type).to eq("json")
      expect(response.folio).to eq(4321)
      expect(response.document?).to be true
      expect(response.document.type).to eq(33)
      expect(response.document.amount).to eq(1190)
    end

    it "returns the plain status of a status query" do
      stub_query("status", { estado: "Aceptado", token: token })

      response = documents.find_by_token(token: token, value: "status")

      expect(response.status).to eq("Aceptado")
      expect(response.document.status).to eq("Aceptado")
    end

    it "returns the base64 PDF and the folio of a pdf query" do
      pdf_binary = "pdf binary content"
      stub_query("pdf", { pdf: Base64.encode64(pdf_binary), folio: 12345 })

      response = documents.find_by_token(token: token, value: "pdf")

      expect(response.folio).to eq(12345)
      expect(response.decode_pdf).to eq(pdf_binary)
    end

    it "returns the base64 content of xml and cedible queries" do
      stub_query("xml", { xml: "base64xmlcontent", folio: 12345 })
      stub_query("cedible", { cedible: "base64cediblecontent", folio: 12345 })

      expect(documents.find_by_token(token: token, value: "xml").xml).to eq("base64xmlcontent")
      expect(documents.find_by_token(token: token, value: "cedible").cedible).to eq("base64cediblecontent")
    end

    it "raises ArgumentError for invalid value" do
      expect do
        documents.find_by_token(token: token, value: "invalid")
      end.to raise_error(ArgumentError, /value must be one of/)
    end

    it "raises ArgumentError for empty token" do
      expect do
        documents.find_by_token(token: "", value: "json")
      end.to raise_error(ArgumentError, "token is required")
    end

    it "raises ArgumentError for nil token" do
      expect do
        documents.find_by_token(token: nil, value: "json")
      end.to raise_error(ArgumentError, "token is required")
    end

    # Asserts the path that actually travels, so a token can't escape its path segment and the
    # escaping isn't undone or doubled by HTTParty.
    it "escapes the token so it stays inside its path segment" do
      request = stub_request(:get, "#{client.base_url}/v2/dte/document/abc%2Fstatus%3Fx%3D1%23y/json")
        .to_return(status: 200, body: { folio: 1 }.to_json, headers: { "Content-Type" => "application/json" })

      response = documents.find_by_token(token: "abc/status?x=1#y", value: "json")

      expect(request).to have_been_requested
      expect(response.token).to eq("abc/status?x=1#y")
    end
  end
end
