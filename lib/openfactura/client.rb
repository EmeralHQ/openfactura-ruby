# frozen_string_literal: true

require "httparty"
require "json"
require "net/http"
require "openssl"
require "socket"
require_relative "config"
require_relative "error"

module Openfactura
  # HTTP client for Open Factura API
  class Client
    DEFAULT_ENVIRONMENT = :sandbox
    DEFAULT_TIMEOUT = 30
    DEFAULT_MAX_RETRIES = 2
    VALID_ENVIRONMENTS = %i[sandbox production].freeze

    # Backoff when a 429 does not say how long to wait, and for 5xx: RETRY_BASE_DELAY * 2^(n-1) seconds
    # before retry n, plus up to RETRY_BASE_DELAY of random jitter so concurrent clients spread out.
    RETRY_BASE_DELAY = 0.5
    # The API puts the wait in the 429 body text, not in a Retry-After header:
    # { "statusCode": 429, "message": "Rate limit is exceeded. Try again in X seconds." }
    RETRY_AFTER_PATTERN = /try again in (\d+(?:\.\d+)?) seconds?/i

    # Transport-level failures, the only exceptions this client translates into ApiError. Everything
    # else propagates untouched: an ApiError from handle_response keeps its status_code and
    # response_body, and a bug in the gem (NoMethodError, TypeError…) surfaces as itself instead of
    # being disguised as an API failure with its backtrace lost (see #12).
    #
    # Do NOT add a `rescue StandardError` fallback here. That is exactly what this fix removes.
    TIMEOUT_ERRORS = [
      Timeout::Error, # Net::OpenTimeout and Net::ReadTimeout descend from this
      Net::ReadTimeout,
      Net::OpenTimeout,
    ].freeze

    CONNECTION_ERRORS = [
      SocketError,             # DNS resolution failure
      OpenSSL::SSL::SSLError,  # TLS handshake/certificate failure
      Errno::ECONNREFUSED,
      Errno::ECONNRESET,
      Errno::EHOSTUNREACH,
      Errno::ENETUNREACH,
      Errno::EPIPE,
      EOFError,                # connection closed mid-response
      HTTParty::Error,         # e.g. RedirectionTooDeep
    ].freeze

    attr_reader :api_key, :environment, :timeout, :logger, :base_url, :documents, :organizations

    attr_reader :max_retries, :validate_totals

    # A self-contained, immutable client. Every option it needs is passed in and frozen here, so a
    # request never consults global state: two clients built with different keys are fully
    # independent, and a client is safe to share across threads (see #11).
    #
    # `Openfactura::Config` is deliberately NOT read here. It survives only as the source of
    # defaults for the facade's default client (`Openfactura.documents`), and the facade resolves it
    # once at construction time. The frozen `Config::ENVIRONMENT_URLS` constant read below is not
    # that global state — it is a lookup table, not mutable configuration.
    #
    # @param api_key [String] contributor API key. Required: there is no global fallback
    # @param environment [Symbol] :sandbox (default) or :production
    # @param timeout [Integer, Float] request timeout in seconds; must be positive
    # @param logger [Logger, nil] receives method/path and redacted headers; never the body
    # @param api_base_url [String, nil] overrides the environment-derived base URL
    # @param max_retries [Integer] retries after a 429 or 5xx (default 2; 0 disables them). A GET is
    #   always retried; a POST only when it carries an Idempotency-Key, which `Documents#emit` always
    #   sends, so a retried emission cannot get a second folio
    # @param validate_totals [Boolean] make `Documents#emit` check that Totales add up before the
    #   request (default false: the SII accepts a DTE whose arithmetic is wrong). See
    #   DSL::TotalsValidation
    # @raise [Openfactura::ValidationError] if the api_key is blank, the environment is unknown, the
    #   timeout is not a positive number, max_retries is not a non-negative Integer or
    #   validate_totals is not true or false
    def initialize(api_key:, environment: DEFAULT_ENVIRONMENT, timeout: DEFAULT_TIMEOUT, logger: nil,
      api_base_url: nil, max_retries: DEFAULT_MAX_RETRIES, validate_totals: false)
      @api_key = api_key
      # Only a String is converted: anything else that is not :sandbox or :production must reach
      # validate! as-is and raise ValidationError, not a NoMethodError from calling to_sym on it.
      @environment = environment.nil? ? DEFAULT_ENVIRONMENT : environment
      @environment = @environment.to_sym if @environment.is_a?(String)
      @timeout = timeout || DEFAULT_TIMEOUT
      @logger = logger
      @max_retries = max_retries.nil? ? DEFAULT_MAX_RETRIES : max_retries
      @validate_totals = validate_totals.nil? ? false : validate_totals
      validate!

      @base_url = api_base_url || Config::ENVIRONMENT_URLS.fetch(@environment)
      headers = { "Content-Type" => "application/json", "apikey" => @api_key }.freeze
      @default_options = { timeout: @timeout, headers: headers }.freeze

      # Built eagerly rather than memoized on first call: memoizing would mean writing to an ivar
      # from whatever thread got there first, which is exactly the race this redesign removes.
      @documents = DSL::Documents.new(self)
      @organizations = DSL::Organizations.new(self)
      freeze
    end

    # Perform GET request
    def get(path, options = {})
      request(:get, path, options)
    end

    # Perform POST request
    def post(path, options = {})
      options = options.dup
      # Convert body hash to JSON if it's a hash. Header merging happens centrally in `request`.
      options[:body] = options[:body].to_json if options[:body].is_a?(Hash)
      request(:post, path, options)
    end

    # The default Object#inspect prints every ivar, the api_key and the apikey header included, and
    # it is what the Rails console, `pp` and debug logs show. DSL::Documents and DSL::Organizations
    # inspect their @client through this method, so they are covered too.
    def inspect
      "#<#{self.class.name} environment=#{@environment.inspect} base_url=#{@base_url.inspect} " \
        "api_key=[FILTERED]>"
    end

    private

    def validate!
      raise ValidationError, "API key is required" if @api_key.nil? || @api_key.to_s.strip.empty?

      unless VALID_ENVIRONMENTS.include?(@environment)
        raise ValidationError, "Environment must be :sandbox or :production, got #{@environment.inspect}"
      end

      # A String such as "30" is rejected rather than converted: it only reaches here by mistake, and
      # Net::HTTP would fail on it at request time instead of here.
      unless (@timeout.is_a?(Integer) || @timeout.is_a?(Float)) && @timeout.positive?
        raise ValidationError, "Timeout must be a positive number of seconds, got #{@timeout.inspect}"
      end

      unless @max_retries.is_a?(Integer) && !@max_retries.negative?
        raise ValidationError, "max_retries must be a non-negative Integer, got #{@max_retries.inspect}"
      end

      # A truthy String such as "false" would turn the check on: only the two booleans are accepted.
      unless [true, false].include?(@validate_totals)
        raise ValidationError, "validate_totals must be true or false, got #{@validate_totals.inspect}"
      end
    end

    # Retries a 429 or 5xx up to max_retries times, then raises the last error. Other errors, including
    # transport failures, are not retried here.
    def request(method, path, options = {})
      merged = build_options(options)
      attempt = 0

      begin
        perform(method, path, merged)
      rescue Openfactura::RateLimitError, Openfactura::ServerError => e
        raise unless attempt < @max_retries && retryable?(method, merged[:headers])

        attempt += 1
        delay = retry_delay(e, attempt)
        @logger&.warn("[OpenFactura] #{e.class.name.split("::").last}, retry #{attempt}/#{@max_retries} in #{delay.round(2)}s")
        Kernel.sleep(delay)
        retry
      end
    end

    # A GET has no side effects. A POST is only safe to repeat with an Idempotency-Key: the API then
    # answers a repeat with OF-06 (and the token of the DTE it already emitted) instead of emitting again.
    def retryable?(method, headers)
      method == :get || (method == :post && headers.any? { |key, _| key.to_s.casecmp?("Idempotency-Key") })
    end

    def retry_delay(error, attempt)
      seconds = error.message[RETRY_AFTER_PATTERN, 1] if error.is_a?(Openfactura::RateLimitError)
      return seconds.to_f if seconds

      (RETRY_BASE_DELAY * (2**(attempt - 1))) + Random.rand(RETRY_BASE_DELAY)
    end

    def perform(method, path, merged)
      log_request(method, path, merged)

      begin
        # HTTParty doesn't raise exceptions for non-2xx by default; the status is checked in
        # handle_response. Dispatch through HTTParty's module functions with fully-formed per-request
        # options so no shared class-level state is read or written (see #6).
        response = HTTParty.public_send(method, "#{@base_url}#{path}", merged)
        handle_response(response)
      rescue *TIMEOUT_ERRORS => e
        raise Openfactura::ApiError.new("Request timeout: #{e.message}")
      rescue *CONNECTION_ERRORS => e
        raise Openfactura::ApiError.new("Connection failed: #{e.message}")
      end
    end

    def handle_response(response)
      case response.code
      when 200..299
        parse_response(response)
      when 401
        error_message = extract_error_message(response.body) || "Authentication failed. Please check your API key."
        raise Openfactura::AuthenticationError.new(error_message)
      when 404
        error_message = extract_error_message(response.body) || "Resource not found"
        raise Openfactura::NotFoundError.new(error_message)
      when 429
        error_message = extract_error_message(response.body) || "Rate limit exceeded"
        raise Openfactura::RateLimitError.new(error_message)
      when 500..599
        error_message = extract_error_message(response.body) || "Server error: #{response.body}"
        raise Openfactura::ServerError.new(error_message)
      else
        # For 400 and other client errors, try to extract meaningful error message
        error_message = extract_error_message(response.body)
        base_message = if error_message
          "API request failed with status #{response.code}: #{error_message}"
        else
          "API request failed with status #{response.code}"
        end
        raise Openfactura::ApiError.new(
          base_message,
          status_code: response.code,
          response_body: response.body
        )
      end
    end

    def extract_error_message(body)
      payload = ErrorPayload.parse(body)
      return payload.summary if payload

      # Not a JSON object: return the raw body, truncated
      body[0..200] if body.is_a?(String) && !body.empty?
    end

    def parse_response(response)
      return response.body if response.body.empty?
      return response.parsed_response if response.parsed_response

      JSON.parse(response.body)
    rescue JSON::ParserError
      response.body
    end

    # Merge per-call options over the instance defaults without mutating either the caller's
    # options or the frozen instance defaults. Headers are merged so the apikey/Content-Type
    # defaults survive alongside per-call headers (e.g. Idempotency-Key).
    def build_options(options)
      headers = @default_options[:headers].merge(options[:headers] || {})
      @default_options.merge(options).merge(headers: headers)
    end

    # Header names whose value must never reach the logs (case-insensitive).
    SENSITIVE_HEADERS = ["apikey"].freeze

    def log_request(method, path, options)
      return unless @logger

      @logger.info("[OpenFactura] #{method.upcase} #{path}")
      # Never log the request body (it carries the DTE with real RUTs and amounts) and redact the
      # apikey. Only method, path and the non-sensitive headers (e.g. Idempotency-Key) are logged.
      @logger.debug("[OpenFactura] headers: #{redact_headers(options[:headers])}")
    end

    def redact_headers(headers)
      return "{}" unless headers.is_a?(Hash)

      headers.to_h do |key, value|
        [key, SENSITIVE_HEADERS.include?(key.to_s.downcase) ? "[FILTERED]" : value]
      end.inspect
    end
  end
end
