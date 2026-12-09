# frozen_string_literal: true

require "json"

module Openfactura
  # Base error class for all Open Factura API errors
  class Error < StandardError; end

  # Reads an API error body, given as a Hash or a JSON string, in the two shapes the API uses: the
  # OF-xx object `{ "error": { code, message, details, token } }` of document emission, and the flat
  # `{ "message": "...", "details": [...] }` of everything else. Keys may be Strings or Symbols.
  #
  # The only place that knows those shapes: Client, ApiError, DocumentError and Documents#emit all
  # read errors through it (#18). Internal, hence the private_constant below.
  class ErrorPayload
    class << self
      # @return [ErrorPayload, nil] nil unless the body is a Hash or a JSON object
      def parse(body)
        data = body.is_a?(String) && !body.empty? ? JSON.parse(body) : body
        new(data) if data.is_a?(Hash)
      rescue JSON::ParserError
        nil
      end
    end

    # data: the whole body. error_object: its OF-xx `error` Hash, or nil for a flat body.
    attr_reader :data, :error_object

    def initialize(data)
      @data = data
      error = read(data, :error)
      @error_object = error if error.is_a?(Hash)
    end

    def code
      read(@error_object, :code) if @error_object
    end

    # The token of the DTE already emitted, on OF-06. The docs put it in `error.token`, but the sandbox
    # sends it as a detail: `"details": [{ "field": "token", "issue": "<token>" }]`. Both are read.
    def token
      return unless @error_object

      read(@error_object, :token) || details.find { |d| d.is_a?(Hash) && read(d, :field) == "token" }&.then { |d| read(d, :issue) }
    end

    # The `message` inside the error object; nil for a flat body.
    def object_message
      read(@error_object, :message) if @error_object
    end

    # The error object's message. Without one, the body has no fixed key for it: the first of
    # message, error and detail, unwrapping one nested Hash.
    def message
      return object_message if object_message

      message = read(@data, :message) || read(@data, :error) || read(@data, :detail)
      message = read(message, :message) || read(message, :error) if message.is_a?(Hash)
      message
    end

    # @return [Array] the error object's details, or the flat body's; [] when absent
    def details
      details = read(@error_object || @data, :details)
      details.is_a?(Array) ? details : []
    end

    # "[OF-02] message" when the error object has both; otherwise the bare message, or nil.
    def summary
      return "[#{code}] #{object_message}" if code && object_message

      message&.to_s
    end

    private

    def read(hash, key)
      hash[key] || hash[key.to_s]
    end
  end
  private_constant :ErrorPayload

  # Error raised when API request fails
  class ApiError < Error
    attr_reader :status_code, :response_body

    def initialize(message, status_code: nil, response_body: nil)
      super(message)
      @status_code = status_code
      @response_body = response_body
    end

    # Override to_s to include response body information when available
    def to_s
      base_message = super
      return base_message unless @response_body

      error_details = extract_error_details
      return "#{base_message}\n#{error_details}" if error_details

      if @response_body.is_a?(String)
        truncated = @response_body.length > 500 ? "#{@response_body[0..500]}..." : @response_body
        "#{base_message}\nResponse: #{truncated}"
      else
        base_message
      end
    end

    private

    # OF-xx body: "[OF-02] message\nDetails:\n  - field: issue". Flat body: "Error: message\nDetails: a, b".
    def extract_error_details
      payload = ErrorPayload.parse(@response_body)
      return unless payload

      if payload.object_message || (payload.error_object && payload.details.any?)
        heading = payload.summary if payload.object_message
        details = payload.details.map { |detail| format_detail(detail) }.join("\n  - ")
        details = "Details:\n  - #{details}" unless details.empty?
      else
        heading = "Error: #{payload.message}" if payload.message
        # `map(&:to_s)` is not redundant here: details comes from the API, and a bare
        # `join` would recursively flatten a nested array instead of inspecting it.
        details = payload.details.map(&:to_s).join(", ") # rubocop:disable Style/MapJoin
        details = "Details: #{details}" unless details.empty?
      end
      message = [heading, details].reject { |part| part.nil? || part.empty? }.join("\n")
      return message unless message.empty?

      relevant_keys = payload.data.keys.select { |k| k.to_s.match?(/error|message|detail|validation|field/i) }
      "Error details: #{relevant_keys.map { |k| "#{k}: #{payload.data[k]}" }.join(", ")}" if relevant_keys.any?
    end

    def format_detail(detail)
      return detail.to_s unless detail.is_a?(Hash)

      field = detail[:field] || detail["field"]
      issue = detail[:issue] || detail["issue"]
      field && issue ? "#{field}: #{issue}" : detail.to_s
    end
  end

  # Error raised when authentication fails
  class AuthenticationError < ApiError
    def initialize(message = "Authentication failed. Please check your API key.")
      super(message, status_code: 401)
    end
  end

  # Error raised when request is invalid
  class ValidationError < Error
    attr_reader :errors

    def initialize(message, errors: {})
      super(message)
      @errors = errors
    end
  end

  # Error raised when resource is not found
  class NotFoundError < ApiError
    def initialize(message = "Resource not found")
      super(message, status_code: 404)
    end
  end

  # Error raised when rate limit is exceeded
  class RateLimitError < ApiError
    def initialize(message = "Rate limit exceeded")
      super(message, status_code: 429)
    end
  end

  # Error raised when server error occurs
  class ServerError < ApiError
    def initialize(message = "Internal server error")
      super(message, status_code: 500)
    end
  end
end
