# frozen_string_literal: true

require_relative "../error"

module Openfactura
  module DSL
    # Validates a RUT before it travels to the SII, where a malformed one fails with an opaque error
    # after the call is spent (#16). The SII format (formato-dte-sii.md): a numeric body between 100.000
    # and 99.000.000, a hyphen, and a check digit 0-9 or K that matches the body by modulo 11.
    # 55555555-5, the RUT for foreigners without one (export, Factura Turista), passes modulo 11.
    module RutValidation
      RUT_FORMAT = /\A(\d+)-([\dkK])\z/
      RUT_BODY_RANGE = (100_000..99_000_000)
      MODULO_11_WEIGHTS = [2, 3, 4, 5, 6, 7].freeze

      private

      # @param api_key [String] SII name of the field, for the message, e.g. "RUTRecep"
      # @param scope [Symbol] key of ValidationError#errors, e.g. :receiver
      # @raise [ValidationError] if @rut is malformed, out of range or has the wrong check digit
      def validate_rut!(api_key, scope)
        problem = rut_problem(@rut.to_s)
        return unless problem

        raise Openfactura::ValidationError.new(
          "#{self.class.name.split("::").last} validation failed: rut (#{api_key}) #{problem}",
          errors: { scope => [:rut] },
        )
      end

      def rut_problem(rut)
        match = RUT_FORMAT.match(rut)
        return "must be the body, a hyphen and the check digit, without dots (e.g. 76795561-8), got #{rut.inspect}" unless match

        body, check_digit = match.captures
        unless RUT_BODY_RANGE.cover?(body.to_i)
          return "is out of range: the body must be between 100.000 and 99.000.000, got #{rut.inspect}"
        end

        expected = modulo_11_check_digit(body)
        "has an invalid check digit (expected #{expected}, got #{check_digit})" unless check_digit.upcase == expected
      end

      def modulo_11_check_digit(body)
        sum = body.reverse.each_char.with_index.sum { |digit, i| digit.to_i * MODULO_11_WEIGHTS[i % 6] }
        case 11 - (sum % 11)
        when 11 then "0"
        when 10 then "K"
        else (11 - (sum % 11)).to_s
        end
      end
    end
  end
end
