# frozen_string_literal: true

require "date"
require_relative "../error"

module Openfactura
  module DSL
    # Reference (Referencia) to another document: the invoice a credit or debit note corrects, a
    # purchase order, a dispatch guide. Credit and debit notes (56, 61, 111, 112) must carry at least
    # one, with a code (CodRef); the API rejects them otherwise ("Debe tener datos referencia").
    # Field rules: SII formato DTE, section E (formato-dte-sii.md §8).
    class Reference
      # CodRef values (SII formato DTE, table 8.d)
      VOID = 1            # Anula documento de referencia
      CORRECT_TEXT = 2    # Corrige texto del documento de referencia
      CORRECT_AMOUNTS = 3 # Corrige montos
      CODES = [VOID, CORRECT_TEXT, CORRECT_AMOUNTS].freeze

      REASON_MAX_LENGTH = 90

      REQUIRED_FIELDS = %i[line_number document_type folio date].freeze

      attr_accessor :line_number, :document_type, :folio, :date, :code, :reason

      # @param attributes [Hash] line_number, document_type, folio, date, code, reason
      def initialize(attributes = {})
        @line_number = attributes[:line_number] || attributes["line_number"]
        @document_type = attributes[:document_type] || attributes["document_type"]
        @folio = attributes[:folio] || attributes["folio"]
        @date = attributes[:date] || attributes["date"]
        @code = attributes[:code] || attributes["code"]
        @reason = attributes[:reason] || attributes["reason"]
      end

      # @return [Hash] Reference structure in API format
      # @raise [ValidationError] if a required field is missing or the code is not 1, 2 or 3
      def to_api_hash
        validate_required_fields!
        validate_code!

        {
          NroLinRef: @line_number.to_i,
          TpoDocRef: @document_type.to_s,
          FolioRef: @folio.to_s,
          FchRef: @date.is_a?(Date) ? @date.strftime("%Y-%m-%d") : @date.to_s,
          CodRef: @code&.to_i,
          RazonRef: @reason&.to_s&.slice(0, REASON_MAX_LENGTH),
        }.compact
      end

      # Alias for to_api_hash for compatibility
      def to_h
        to_api_hash
      end

      private

      FIELD_NAMES = {
        line_number: "line_number (NroLinRef)",
        document_type: "document_type (TpoDocRef)",
        folio: "folio (FolioRef)",
        date: "date (FchRef)",
      }.freeze
      private_constant :FIELD_NAMES

      def validate_required_fields!
        missing_fields = REQUIRED_FIELDS.select do |field|
          value = instance_variable_get("@#{field}")
          value.nil? || (value.is_a?(String) && value.strip.empty?)
        end
        return if missing_fields.empty?

        raise Openfactura::ValidationError.new(
          "Reference validation failed: Missing required fields: #{missing_fields.map { |f| FIELD_NAMES[f] }.join(", ")}",
          errors: { reference: missing_fields },
        )
      end

      def validate_code!
        return if @code.nil? || CODES.include?(Integer(@code, exception: false))

        raise Openfactura::ValidationError.new(
          "Reference validation failed: code (CodRef) must be 1 (void), 2 (correct text) or 3 (correct amounts), " \
            "got #{@code.inspect}",
          errors: { reference: [:code] },
        )
      end
    end
  end
end
