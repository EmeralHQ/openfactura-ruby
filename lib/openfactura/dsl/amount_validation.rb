# frozen_string_literal: true

require_relative "../error"

module Openfactura
  module DSL
    # Rejects an amount the gem could not send as it was given. `to_api_hash` converts amounts with
    # `to_i`/`to_f`, which never fail: "abc" becomes 0 (#15) and 1190.5 becomes 1190 (#64). The DTE
    # then goes out for another amount, and the SII accepts it, because it only rejects missing
    # fields or structural errors. Correcting it takes a credit note.
    #
    # So an amount must be a real number or a numeric String ("119000", "48297.9", "-500") with no
    # more decimals than its field admits, and the gem never rounds one: rounding is the caller's
    # decision. nil is left to the required-field check.
    module AmountValidation
      NUMERIC_STRING = /\A\s*-?\d+(\.\d+)?\s*\z/

      # Significant digits the API keeps in QtyItem and PrcItem. It accepts a number with more and
      # rounds the rest off in the DTE itself: 123456789.123456 is emitted as 123456789.12346
      # (verified on the sandbox on 2026-12-13).
      MAX_SIGNIFICANT_DIGITS = 14

      private

      # @param fields [Hash{Symbol => String}] attribute => API key, e.g. { amount: "MontoItem" }
      # @param scope [Symbol] key of ValidationError#errors, e.g. :dte_item
      # @param decimals [Hash{Symbol => Integer}] decimals an attribute admits, e.g. { price: 6 }.
      #   One that is not listed is a whole number
      # @raise [ValidationError] naming every invalid field, with the value received
      def validate_amounts!(fields, scope, decimals: {})
        problems = fields.filter_map do |field, api_key|
          value = instance_variable_get("@#{field}")
          problem = amount_problem(value, decimals.fetch(field, 0)) unless value.nil?
          [field, "#{field} (#{api_key}) #{problem}: #{value.inspect}"] if problem
        end.to_h
        return if problems.empty?

        raise Openfactura::ValidationError.new(
          "#{self.class.name.split("::").last} validation failed: #{problems.values.join(", ")}",
          errors: { scope => problems.keys },
        )
      end

      # @return [String, nil] why the value cannot be sent as given with that many decimals
      def amount_problem(value, decimals)
        return "is not numeric" unless numeric_amount?(value)

        scaled = exact_amount(value) * (10**decimals)
        if scaled.denominator != 1
          decimals.zero? ? "must be a whole number" : "has more than #{decimals} decimals"
        elsif decimals.positive? && significant_digits(scaled.numerator) > MAX_SIGNIFICANT_DIGITS
          "has more than #{MAX_SIGNIFICANT_DIGITS} significant digits"
        end
      end

      def significant_digits(integer)
        integer.abs.to_s.sub(/0+\z/, "").length
      end

      # Complex is Numeric too, but it has no integer value to send.
      def numeric_amount?(value)
        return value.real? && value.finite? if value.is_a?(Numeric)

        value.is_a?(String) && value.match?(NUMERIC_STRING)
      end

      # The value as written. A Float goes through to_s, its shortest text that reads back as the
      # same Float: 0.1 is 1/10, not the binary fraction that Rational(0.1) would return.
      def exact_amount(value)
        Rational(value.is_a?(Float) ? value.to_s : value)
      end
    end
  end
end
