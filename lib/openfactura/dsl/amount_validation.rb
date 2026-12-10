# frozen_string_literal: true

require_relative "../error"

module Openfactura
  module DSL
    # Rejects amount fields that are not numbers. `to_api_hash` converts amounts with `to_i`/`to_f`,
    # which turn "abc" into 0 without a word: the DTE then goes out for $0, and the SII accepts it,
    # because it only rejects missing fields or structural errors. Correcting it takes a credit note
    # (#15). Real numbers and numeric Strings ("119000", "48297.9", "-500") are accepted; nil is left to
    # the required-field check.
    module AmountValidation
      NUMERIC_STRING = /\A\s*-?\d+(\.\d+)?\s*\z/

      private

      # @param fields [Hash{Symbol => String}] attribute => API key, e.g. { amount: "MontoItem" }
      # @param scope [Symbol] key of ValidationError#errors, e.g. :dte_item
      # @raise [ValidationError] naming every field that is not numeric, with the value received
      def validate_amounts!(fields, scope)
        invalid = fields.reject do |field, _|
          value = instance_variable_get("@#{field}")
          value.nil? || numeric_amount?(value)
        end
        return if invalid.empty?

        problems = invalid.map do |field, api_key|
          "#{field} (#{api_key}) is not numeric: #{instance_variable_get("@#{field}").inspect}"
        end
        raise Openfactura::ValidationError.new(
          "#{self.class.name.split("::").last} validation failed: #{problems.join(", ")}",
          errors: { scope => invalid.keys },
        )
      end

      # Complex is Numeric too, but it has no integer value to send.
      def numeric_amount?(value)
        return value.real? && value.finite? if value.is_a?(Numeric)

        value.is_a?(String) && value.match?(NUMERIC_STRING)
      end
    end
  end
end
