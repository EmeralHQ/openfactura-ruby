# frozen_string_literal: true

require "logger"
require "stringio"

RSpec.describe Openfactura::Client do
  # El cliente se construye con sus propias opciones: no lee Openfactura::Config, así que estos
  # specs ya no dependen de dejar el estado global en una forma particular.
  let(:config) { Openfactura::Config }
  let(:base_url) { Openfactura::Config::SANDBOX_URL }
  let(:client) { described_class.new(api_key: "test-api-key", environment: :sandbox) }

  describe "#get" do
    it "makes a GET request" do
      stub_request(:get, "#{base_url}/v1/test")
        .with(headers: { "apikey" => "test-api-key", "Content-Type" => "application/json" })
        .to_return(status: 200, body: '{"success": true}', headers: { "Content-Type" => "application/json" })

      response = client.get("/v1/test")
      expect(response["success"] || response[:success]).to be true
    end

    it "raises AuthenticationError on 401" do
      stub_request(:get, "#{base_url}/v1/test")
        .to_return(status: 401, body: "", headers: { "Content-Type" => "application/json" })

      expect { client.get("/v1/test") }.to raise_error(Openfactura::AuthenticationError)
    end

    it "raises NotFoundError on 404" do
      stub_request(:get, "#{base_url}/v1/test")
        .to_return(status: 404, body: "", headers: { "Content-Type" => "application/json" })

      expect { client.get("/v1/test") }.to raise_error(Openfactura::NotFoundError)
    end
  end

  describe "#post" do
    it "makes a POST request with body" do
      stub_request(:post, "#{base_url}/v1/test")
        .with(
          headers: { "apikey" => "test-api-key", "Content-Type" => "application/json" },
          body: "{\"name\":\"test\"}"
        )
        .to_return(status: 200, body: '{"id": 1}', headers: { "Content-Type" => "application/json" })

      response = client.post("/v1/test", body: { name: "test" })
      expect(response["id"] || response[:id]).to eq(1)
    end

    it "extracts error message from Open Factura error format" do
      error_response = {
        error: {
          message: "Faltan datos obligatorios",
          code: "OF-01",
          details: [
            { field: "Encabezado.Emisor.RUTEmisor", issue: "Campo requerido" },
            { field: "Encabezado.Receptor.RUTRecep", issue: "Campo requerido" }
          ]
        }
      }.to_json

      stub_request(:post, "#{base_url}/v1/test")
        .to_return(status: 400, body: error_response, headers: { "Content-Type" => "application/json" })

      expect do
        client.post("/v1/test", body: {})
      end.to raise_error(Openfactura::ApiError) do |error|
        # Regresión de #8: el re-wrap del 400 borraba status_code y response_body.
        expect(error.status_code).to eq(400)
        expect(error.response_body).to eq(error_response)
        # Verify error message includes code and message from Open Factura format
        expect(error.message).to include("[OF-01]")
        expect(error.message).to include("Faltan datos obligatorios")
        # Verify details are included in the message
        expect(error.message).to include("Encabezado.Emisor.RUTEmisor: Campo requerido")
        expect(error.message).to include("Encabezado.Receptor.RUTRecep: Campo requerido")
      end
    end

    it "includes error details in message for Open Factura format" do
      error_response = {
        error: {
          message: "Validación de Campos",
          code: "OF-10",
          details: [
            { field: "RUTRecep", issue: "El campo es requerido" },
            { field: "FchEmis", issue: "Formato de fecha inválido" }
          ]
        }
      }.to_json

      stub_request(:post, "#{base_url}/v1/test")
        .to_return(status: 400, body: error_response, headers: { "Content-Type" => "application/json" })

      expect do
        client.post("/v1/test", body: {})
      end.to raise_error(Openfactura::ApiError) do |error|
        expect(error.message).to include("[OF-10]")
        expect(error.message).to include("Validación de Campos")
        expect(error.message).to include("RUTRecep: El campo es requerido")
        expect(error.message).to include("FchEmis: Formato de fecha inválido")
      end
    end

    it "merges custom headers with the default headers" do
      stub_request(:post, "#{base_url}/v1/test")
        .with(headers: { "apikey" => "test-api-key", "X-Custom" => "yes" })
        .to_return(status: 200, body: "{}", headers: { "Content-Type" => "application/json" })

      expect { client.post("/v1/test", headers: { "X-Custom" => "yes" }, body: {}) }.not_to raise_error
    end
  end

  describe "HTTP error handling" do
    it "raises RateLimitError on 429" do
      stub_request(:get, "#{base_url}/v1/test")
        .to_return(status: 429, body: "", headers: { "Content-Type" => "application/json" })

      expect { client.get("/v1/test") }.to raise_error(Openfactura::RateLimitError, /Rate limit exceeded/)
    end

    it "raises ServerError on 500" do
      stub_request(:get, "#{base_url}/v1/test")
        .to_return(status: 500, body: "boom", headers: { "Content-Type" => "text/plain" })

      expect { client.get("/v1/test") }.to raise_error(Openfactura::ServerError)
    end

    it "raises ApiError on an unmapped 4xx without an error body" do
      stub_request(:get, "#{base_url}/v1/test")
        .to_return(status: 418, body: "", headers: { "Content-Type" => "application/json" })

      expect { client.get("/v1/test") }.to raise_error(Openfactura::ApiError, /418/)
    end

    it "preserves status_code and response_body on an unmapped 4xx error" do
      stub_request(:get, "#{base_url}/v1/test")
        .to_return(status: 418, body: '{"error":"teapot"}', headers: { "Content-Type" => "application/json" })

      expect { client.get("/v1/test") }.to raise_error(Openfactura::ApiError) do |error|
        expect(error.status_code).to eq(418)
        expect(error.response_body).to include("teapot")
      end
    end

    it "wraps a network timeout in an ApiError" do
      stub_request(:get, "#{base_url}/v1/test").to_timeout

      expect { client.get("/v1/test") }.to raise_error(Openfactura::ApiError, /Request timeout/)
    end

    it "preserves the original exception as the cause when wrapping a timeout" do
      stub_request(:get, "#{base_url}/v1/test").to_timeout

      expect { client.get("/v1/test") }.to raise_error(Openfactura::ApiError) do |error|
        expect(error.cause).to be_a(Timeout::Error)
      end
    end

    # Cada uno de estos es un fallo de transporte real: el request nunca llegó a producir una
    # respuesta HTTP, así que no hay status que mapear y ApiError es la traducción correcta.
    {
      "a refused connection" => Errno::ECONNREFUSED.new("Connection refused"),
      "a DNS resolution failure" => SocketError.new("Failed to open TCP connection"),
      "a TLS handshake failure" => OpenSSL::SSL::SSLError.new("certificate verify failed"),
      "a connection reset mid-response" => Errno::ECONNRESET.new("Connection reset by peer"),
    }.each do |description, exception|
      it "wraps #{description} in an ApiError" do
        stub_request(:get, "#{base_url}/v1/test").to_raise(exception)

        expect { client.get("/v1/test") }.to raise_error(Openfactura::ApiError, /Connection failed/)
      end
    end

    # Regresión de #12. Antes, un `rescue StandardError` convertía cualquier bug del propio gem en
    # un falso "error de API": el consumidor veía ApiError("Request failed: undefined method…"),
    # rescataba pensando que era la red, y el backtrace del bug real se perdía.
    it "lets a programming error propagate instead of disguising it as an API failure" do
      stub_request(:get, "#{base_url}/v1/test")
        .to_raise(NoMethodError.new("undefined method `foo' for nil"))

      expect { client.get("/v1/test") }.to raise_error(NoMethodError, /undefined method/)
    end

    it "does not translate a non-transport StandardError into an ApiError" do
      stub_request(:get, "#{base_url}/v1/test").to_raise(RuntimeError.new("boom"))

      expect { client.get("/v1/test") }.to raise_error(RuntimeError, "boom")
    end

    it "extracts a flat top-level message from an error body without an error object" do
      stub_request(:post, "#{base_url}/v1/test")
        .to_return(status: 400, body: '{"detail":"algo salió mal"}', headers: { "Content-Type" => "application/json" })

      expect { client.post("/v1/test", body: {}) }.to raise_error(Openfactura::ApiError, /algo salió mal/)
    end

    it "unwraps a nested message object from an error body" do
      stub_request(:post, "#{base_url}/v1/test")
        .to_return(status: 400, body: '{"message":{"message":"nested detail"}}', headers: { "Content-Type" => "application/json" })

      expect { client.post("/v1/test", body: {}) }.to raise_error(Openfactura::ApiError, /nested detail/)
    end

    it "returns the raw body when the error body is not valid JSON" do
      stub_request(:post, "#{base_url}/v1/test")
        .to_return(status: 400, body: "plain text failure", headers: { "Content-Type" => "text/plain" })

      expect { client.post("/v1/test", body: {}) }.to raise_error(Openfactura::ApiError, /plain text failure/)
    end

    # Regresión de #18: un body JSON válido que no es un objeto hacía que el parseo indexara un
    # String o un Array con un Symbol, y el cliente levantaba TypeError en vez del error tipado.
    { 401 => Openfactura::AuthenticationError, 400 => Openfactura::ApiError }.each do |status, error_class|
      it "raises #{error_class} with the raw body when a #{status} body is JSON but not an object" do
        stub_request(:get, "#{base_url}/v1/test")
          .to_return(status: status, body: '"Unauthorized"', headers: { "Content-Type" => "application/json" })

        expect { client.get("/v1/test") }.to raise_error(error_class) do |error|
          expect(error.to_s).to include('"Unauthorized"')
        end
      end
    end
  end

  # #14: la API limita a 3 req/s y 100 req/min. Kernel.sleep está stubbeado en spec_helper, así que
  # estos specs afirman cuánto esperaría el cliente sin esperar de verdad.
  describe "retry on 429 and 5xx" do
    def json_response(status, body)
      { status: status, body: body.to_json, headers: { "Content-Type" => "application/json" } }
    end

    let(:ok) { json_response(200, { ok: true }) }

    it "waits the seconds a 429 asks for, then retries" do
      request = stub_request(:get, "#{base_url}/v1/test")
        .to_return(json_response(429, { statusCode: 429, message: "Rate limit is exceeded. Try again in 2 seconds." }), ok)

      expect(client.get("/v1/test")).to eq("ok" => true)
      expect(request).to have_been_requested.twice
      expect(Kernel).to have_received(:sleep).with(2.0).once
    end

    it "backs off exponentially when a 429 does not say how long to wait" do
      waits = []
      allow(Kernel).to receive(:sleep) { |seconds| waits << seconds }
      stub_request(:get, "#{base_url}/v1/test")
        .to_return(json_response(429, { message: "API rate limit exceeded" }), json_response(429, { message: "API rate limit exceeded" }), ok)

      expect(client.get("/v1/test")).to eq("ok" => true)
      expect(waits.length).to eq(2)
      expect(waits[0]).to be >= 0.5
      expect(waits[0]).to be < 1.0
      expect(waits[1]).to be >= 1.0
      expect(waits[1]).to be < 1.5
    end

    it "retries a 5xx" do
      request = stub_request(:get, "#{base_url}/v1/test").to_return({ status: 503, body: "" }, ok)

      expect(client.get("/v1/test")).to eq("ok" => true)
      expect(request).to have_been_requested.twice
    end

    { 400 => Openfactura::ApiError, 401 => Openfactura::AuthenticationError, 404 => Openfactura::NotFoundError }
      .each do |status, error_class|
        it "does not retry a #{status}" do
          request = stub_request(:get, "#{base_url}/v1/test").to_return(json_response(status, { message: "no" }), ok)

          expect { client.get("/v1/test") }.to raise_error(error_class)
          expect(request).to have_been_requested.once
          expect(Kernel).not_to have_received(:sleep)
        end
      end

    it "raises the last error once the retries run out" do
      request = stub_request(:get, "#{base_url}/v1/test")
        .to_return(json_response(429, { message: "Rate limit is exceeded. Try again in 1 seconds." }))

      expect { client.get("/v1/test") }.to raise_error(Openfactura::RateLimitError, /Try again in 1 seconds/)
      expect(request).to have_been_requested.times(3)
    end

    it "does not retry at all with max_retries: 0" do
      no_retry = described_class.new(api_key: "test-api-key", max_retries: 0)
      request = stub_request(:get, "#{base_url}/v1/test").to_return({ status: 503, body: "" }, ok)

      expect { no_retry.get("/v1/test") }.to raise_error(Openfactura::ServerError)
      expect(request).to have_been_requested.once
    end

    # Repetir un POST sin Idempotency-Key podría crear el recurso dos veces.
    it "does not retry a POST without an Idempotency-Key" do
      request = stub_request(:post, "#{base_url}/v1/test").to_return({ status: 503, body: "" }, ok)

      expect { client.post("/v1/test", body: {}) }.to raise_error(Openfactura::ServerError)
      expect(request).to have_been_requested.once
    end

    it "retries a POST that carries an Idempotency-Key, whatever its case" do
      request = stub_request(:post, "#{base_url}/v1/test")
        .with(headers: { "Idempotency-Key" => "key-1" })
        .to_return({ status: 503, body: "" }, ok)

      expect(client.post("/v1/test", body: {}, headers: { "idempotency-key" => "key-1" })).to eq("ok" => true)
      expect(request).to have_been_requested.twice
    end
  end

  describe "request logging (secret redaction)" do
    let(:output) { StringIO.new }
    let(:logger) { Logger.new(output, level: Logger::DEBUG) }
    let(:client) { described_class.new(api_key: "test-api-key", environment: :sandbox, logger: logger) }

    it "logs method and path, redacts the apikey, and never logs the request body" do
      stub_request(:post, "#{base_url}/v1/test")
        .to_return(status: 200, body: "{}", headers: { "Content-Type" => "application/json" })

      client.post("/v1/test", body: { rut: "11111111-1", amount: 5000 }, headers: { "Idempotency-Key" => "abc" })

      log = output.string
      expect(log).to include("[OpenFactura] POST /v1/test")
      expect(log).to include("[FILTERED]")           # apikey redacted
      expect(log).to include("Idempotency-Key")      # non-sensitive header still logged
      expect(log).not_to include("test-api-key")     # the real apikey value
      expect(log).not_to include("11111111-1")       # the DTE body (RUT) is never logged
    end
  end

  describe "per-instance connection isolation (multi-tenant)" do
    it "sends each client's own apikey instead of a shared class-level one" do
      client_a = described_class.new(api_key: "key-tenant-a")
      client_b = described_class.new(api_key: "key-tenant-b")

      stub_a = stub_request(:get, "#{base_url}/v1/a")
        .with(headers: { "apikey" => "key-tenant-a" }).to_return(status: 200, body: "{}")
      stub_b = stub_request(:get, "#{base_url}/v1/b")
        .with(headers: { "apikey" => "key-tenant-b" }).to_return(status: 200, body: "{}")

      expect { client_a.get("/v1/a") }.not_to raise_error
      expect { client_b.get("/v1/b") }.not_to raise_error
      expect(stub_a).to have_been_requested
      expect(stub_b).to have_been_requested
    end

    it "ignores Config entirely, so mutating it mid-flight cannot switch a client's tenant" do
      client_a = described_class.new(api_key: "key-tenant-a", environment: :sandbox)

      # El escenario que rompía antes: alguien reconfigura el estado global entre la construcción
      # del cliente y su uso. Un cliente autocontenido no puede verlo.
      config.api_key = "key-tenant-b"
      config.environment = :production

      stub = stub_request(:get, "#{base_url}/v1/a")
        .with(headers: { "apikey" => "key-tenant-a" }).to_return(status: 200, body: "{}")

      client_a.get("/v1/a")
      expect(stub).to have_been_requested
    ensure
      Openfactura.reset!
    end

    it "keeps each client's environment independent" do
      sandbox = described_class.new(api_key: "k", environment: :sandbox)
      production = described_class.new(api_key: "k", environment: :production)

      expect(sandbox.base_url).to eq(Openfactura::Config::SANDBOX_URL)
      expect(production.base_url).to eq(Openfactura::Config::PRODUCTION_URL)
    end

    # `include HTTParty` le daba a la clase verbos y opciones compartidas (Client.get,
    # Client.default_options…): el estado de clase que filtraba la key entre tenants en #6.
    it "exposes no class-level HTTP verbs or options, only per-instance ones" do
      expect(described_class).not_to respond_to(:get, :post, :default_options, :base_uri, :headers)
    end
  end

  describe "construction" do
    it "defaults to the sandbox environment" do
      expect(described_class.new(api_key: "k").environment).to eq(:sandbox)
    end

    it "accepts the environment as a string" do
      expect(described_class.new(api_key: "k", environment: "production").environment).to eq(:production)
    end

    it "lets api_base_url override the environment-derived URL" do
      client = described_class.new(api_key: "k", environment: :production, api_base_url: "https://custom.test")

      expect(client.base_url).to eq("https://custom.test")
    end

    it "requires an api_key" do
      expect { described_class.new(api_key: nil) }
        .to raise_error(Openfactura::ValidationError, /API key is required/)
    end

    it "rejects a blank api_key" do
      expect { described_class.new(api_key: "   ") }
        .to raise_error(Openfactura::ValidationError, /API key is required/)
    end

    it "rejects an unknown environment" do
      expect { described_class.new(api_key: "k", environment: :staging) }
        .to raise_error(Openfactura::ValidationError, /Environment must be/)
    end

    # Un environment de otro tipo levantaba NoMethodError (no existe Integer#to_sym), que un rescue de
    # Openfactura::ValidationError no atrapa.
    it "rejects an environment that is neither a Symbol nor a String with ValidationError" do
      expect { described_class.new(api_key: "k", environment: 1) }
        .to raise_error(Openfactura::ValidationError, "Environment must be :sandbox or :production, got 1")
    end

    it "accepts a positive Integer or Float timeout and defaults a nil one to 30" do
      expect(described_class.new(api_key: "k", timeout: 5).timeout).to eq(5)
      expect(described_class.new(api_key: "k", timeout: 2.5).timeout).to eq(2.5)
      expect(described_class.new(api_key: "k", timeout: nil).timeout).to eq(30)
    end

    it "rejects a timeout that is not a positive number" do
      [0, -5, "30", Float::NAN].each do |timeout|
        expect { described_class.new(api_key: "k", timeout: timeout) }
          .to raise_error(Openfactura::ValidationError, /Timeout must be a positive number of seconds/)
      end
    end

    it "defaults max_retries to 2, also for nil, and accepts 0" do
      expect(described_class.new(api_key: "k").max_retries).to eq(2)
      expect(described_class.new(api_key: "k", max_retries: nil).max_retries).to eq(2)
      expect(described_class.new(api_key: "k", max_retries: 0).max_retries).to eq(0)
    end

    it "rejects a max_retries that is not a non-negative Integer" do
      [-1, 1.5, "2"].each do |max_retries|
        expect { described_class.new(api_key: "k", max_retries: max_retries) }
          .to raise_error(Openfactura::ValidationError, /max_retries must be a non-negative Integer/)
      end
    end

    it "leaves validate_totals off by default, also for nil" do
      expect(described_class.new(api_key: "k").validate_totals).to be(false)
      expect(described_class.new(api_key: "k", validate_totals: nil).validate_totals).to be(false)
      expect(described_class.new(api_key: "k", validate_totals: true).validate_totals).to be(true)
    end

    # "false" is truthy: accepting it would turn the check on for someone who meant to turn it off.
    it "rejects a validate_totals that is not true or false" do
      ["false", "true", 1, 0].each do |validate_totals|
        expect { described_class.new(api_key: "k", validate_totals: validate_totals) }
          .to raise_error(Openfactura::ValidationError, /validate_totals must be true or false/)
      end
    end

    # La inmutabilidad es lo que hace seguro compartir un cliente entre threads: si nada puede
    # reasignar la api_key después de construirlo, no hay ventana donde un thread vea la del otro.
    it "is frozen, so its options cannot be swapped after construction" do
      expect(described_class.new(api_key: "k")).to be_frozen
    end

    # inspect es lo que muestran la consola de Rails, `pp` y los logs de debug: la key no puede
    # aparecer ni en el cliente ni en el DSL que lo envuelve.
    it "never shows the api_key when inspected" do
      client = described_class.new(api_key: "secret-tenant-key", environment: :production)

      expect(client.inspect).to eq(
        "#<Openfactura::Client environment=:production base_url=\"https://api.haulmer.com\" api_key=[FILTERED]>",
      )
      expect(client.documents.inspect).not_to include("secret-tenant-key")
      expect(client.organizations.inspect).not_to include("secret-tenant-key")
      expect(client.pretty_inspect).not_to include("secret-tenant-key")
    end

    it "exposes its own DSL accessors" do
      client = described_class.new(api_key: "k")

      expect(client.documents).to be_a(Openfactura::DSL::Documents)
      expect(client.organizations).to be_a(Openfactura::DSL::Organizations)
    end

    it "returns the same DSL instances on repeated calls" do
      client = described_class.new(api_key: "k")

      expect(client.documents).to be(client.documents)
    end
  end
end
