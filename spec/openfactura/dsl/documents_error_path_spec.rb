# frozen_string_literal: true

# Regression for #9 (OF-xx DocumentError mapping) and #10 (DocumentError hierarchy) at the RIGHT
# level: this drives `emit` through a REAL Client + WebMock, exercising the full
# request → handle_response → rescue → DocumentError path. The existing documents_spec.rb uses
# `instance_double(Client)` and hands in a pre-populated ApiError, which bypasses that path and
# hid these bugs (see #21).
RSpec.describe "Documents#emit error path (real HTTP)" do
  before do
    Openfactura.reset!
    Openfactura::Config.api_key = "test-api-key"
    Openfactura::Config.environment = :sandbox
    Openfactura::Config.api_base_url = nil
  end

  after { Openfactura.reset! }

  let(:dte) { build(:dte) }
  let(:issuer) { build(:issuer) }

  let(:of02_body) do
    {
      error: {
        code: "OF-02",
        message: "Faltan campos obligatorios en el dte",
        details: [{ field: "Encabezado.Receptor.RUTRecep", issue: "required" }]
      }
    }.to_json
  end

  def stub_emit(status:, body:)
    stub_request(:post, "#{Openfactura::Config.base_url}/v2/dte/document")
      .to_return(status: status, body: body, headers: { "Content-Type" => "application/json" })
  end

  it "raises a DocumentError carrying the OF-xx code and details on a 400 business error" do
    stub_emit(status: 400, body: of02_body)

    expect { Openfactura.documents.emit(dte: dte, issuer: issuer) }
      .to raise_error(Openfactura::DocumentError) do |error|
        expect(error.code).to eq("OF-02")
        expect(error.details_for_field("Encabezado.Receptor.RUTRecep")).not_to be_empty
      end
  end

  # Regression for #42: a retry with the same Idempotency-Key gets OF-06, and the token in that body
  # is the only way to recover the DTE the SII already gave a folio to.
  it "keeps the token of the already-emitted DTE on an OF-06 (repeated Idempotency-Key)" do
    token = "c1c13d37566dbdab5a984ab5ebf5e461fba577a3084e44a52151d25a7ded63a8"
    stub_emit(
      status: 400,
      body: { error: { message: "Este DTE ya fue emitido (Idempotency-Key)", code: "OF-06", token: token } }.to_json,
    )

    expect { Openfactura.documents.emit(dte: dte, issuer: issuer, idempotency_key: "retry-key") }
      .to raise_error(Openfactura::DocumentError) do |error|
        expect(error.code).to eq("OF-06")
        expect(error.token).to eq(token)
      end
  end

  # The sandbox does not follow the documented `error.token`: verified on 2026-12-09, it sends the
  # token as a detail. Without reading it there, DocumentError#token was nil against the real API.
  it "reads the OF-06 token from details, where the sandbox actually sends it" do
    token = "49b78fe53dd3052301df13210726238ddc646cf1c2890422df9a3866b15e99c2"
    stub_emit(
      status: 400,
      body: {
        error: {
          message: "Este DTE ya fue emitido (Idempotency-Key)",
          code: "OF-06",
          details: [{ field: "token", issue: token }],
        },
      }.to_json,
    )

    expect { Openfactura.documents.emit(dte: dte, issuer: issuer, idempotency_key: "retry-key") }
      .to raise_error(Openfactura::DocumentError) { |error| expect(error.token).to eq(token) }
  end

  # #14: the retry resends the same Idempotency-Key. If the first attempt did emit before its 5xx,
  # the retry gets OF-06, which is not retried and surfaces with the token to recover the DTE.
  it "retries a 5xx with the same Idempotency-Key and surfaces the OF-06 token it gets back" do
    token = "c1c13d37566dbdab5a984ab5ebf5e461fba577a3084e44a52151d25a7ded63a8"
    of06 = { error: { message: "Este DTE ya fue emitido (Idempotency-Key)", code: "OF-06", token: token } }.to_json
    request = stub_request(:post, "#{Openfactura::Config.base_url}/v2/dte/document")
      .with(headers: { "Idempotency-Key" => "retry-key" })
      .to_return({ status: 503, body: "" }, { status: 400, body: of06, headers: { "Content-Type" => "application/json" } })

    expect { Openfactura.documents.emit(dte: dte, issuer: issuer, idempotency_key: "retry-key") }
      .to raise_error(Openfactura::DocumentError) { |error| expect(error.token).to eq(token) }
    expect(request).to have_been_requested.twice
  end

  it "makes that DocumentError catchable as Openfactura::Error" do
    stub_emit(status: 400, body: of02_body)

    expect { Openfactura.documents.emit(dte: dte, issuer: issuer) }
      .to raise_error(Openfactura::Error)
  end

  it "raises a plain ApiError (not DocumentError) when the 400 body has no OF-xx error object" do
    stub_emit(status: 400, body: '{"detail":"malformed"}')

    expect { Openfactura.documents.emit(dte: dte, issuer: issuer) }
      .to raise_error(Openfactura::ApiError) { |e| expect(e).not_to be_a(Openfactura::DocumentError) }
  end
end
