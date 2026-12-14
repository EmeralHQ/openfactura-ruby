# frozen_string_literal: true

require_relative "../error"

module Openfactura
  module DSL
    # Totals object with standard Ruby attributes
    # Maps to API format when converted to hash
    class Totals
      include AmountValidation

      # Required fields for Totals
      REQUIRED_FIELDS = %i[total_amount].freeze
      AMOUNT_FIELDS = {
        total_amount: "MntTotal",
        net_amount: "MntNeto",
        tax_amount: "IVA",
        exempt_amount: "MntExe",
        period_amount: "MontoPeriodo",
        amount_to_pay: "VlrPagar",
      }.freeze
      # TasaIVA is a percentage of 3 digits and 2 decimals. A rate below 1 is all but certainly a
      # fraction (0.19) passed for the percentage (19) (#66). This is the format only: which rate
      # is in force is the API's call, and today it answers OF-10 to any other than 19.
      TAX_RATE_RANGE = (1..100)
      TAX_RATE_DECIMALS = 2

      attr_accessor :total_amount, :net_amount, :tax_amount, :exempt_amount, :tax_rate, :period_amount, :amount_to_pay

      # Initialize Totals from hash with standard project keys
      # @param attributes [Hash] Hash with standard keys (total_amount, net_amount, etc.)
      def initialize(attributes = {})
        @total_amount = attributes[:total_amount] || attributes["total_amount"]
        @net_amount = attributes[:net_amount] || attributes["net_amount"]
        @tax_amount = attributes[:tax_amount] || attributes["tax_amount"]
        @exempt_amount = attributes[:exempt_amount] || attributes["exempt_amount"]
        @tax_rate = attributes[:tax_rate] || attributes["tax_rate"]
        @period_amount = attributes[:period_amount] || attributes["period_amount"]
        @amount_to_pay = attributes[:amount_to_pay] || attributes["amount_to_pay"]
      end

      # Convert to API format hash (with Spanish/CamelCase keys)
      # @return [Hash] Totals structure in API format
      # @raise [ValidationError] if required fields are missing
      def to_api_hash
        validate_required_fields!
        validate_amounts!(AMOUNT_FIELDS, :totals)
        validate_tax_rate!

        totals = {
          MntTotal: @total_amount.to_i
        }
        totals[:MntNeto] = @net_amount.to_i if @net_amount
        totals[:IVA] = @tax_amount.to_i if @tax_amount
        totals[:MntExe] = @exempt_amount.to_i if @exempt_amount
        totals[:TasaIVA] = format_tax_rate(@tax_rate) if @tax_rate
        totals[:MontoPeriodo] = @period_amount.to_i if @period_amount
        totals[:VlrPagar] = @amount_to_pay.to_i if @amount_to_pay
        totals
      end

      # Alias for to_api_hash for compatibility
      # @return [Hash] Totals structure in API format
      # @raise [ValidationError] if required fields are missing
      def to_h
        to_api_hash
      end

      private

      # The API expects TasaIVA as a string ("19"). The SII only admits decimals
      # when significant, so 19.0 must serialize as "19" and not "19.0".
      # @param value [String, Numeric] Tax rate, already validated
      # @return [String] Tax rate in API format
      def format_tax_rate(value)
        return value.strip if value.is_a?(String)

        # to_f first: BigDecimal("19.5").to_s is "0.195e2" and Rational(39, 2).to_s is "39/2".
        value == value.to_i ? value.to_i.to_s : value.to_f.to_s
      end

      # @raise [ValidationError] unless tax_rate is absent or a percentage the SII admits
      def validate_tax_rate!
        return unless @tax_rate
        return if amount_problem(@tax_rate, TAX_RATE_DECIMALS).nil? && TAX_RATE_RANGE.cover?(exact_amount(@tax_rate))

        raise Openfactura::ValidationError.new(
          "Totals validation failed: tax_rate (TasaIVA) must be a percentage from #{TAX_RATE_RANGE.min} to " \
            "#{TAX_RATE_RANGE.max} with up to #{TAX_RATE_DECIMALS} decimals, such as 19 and not 0.19: #{@tax_rate.inspect}",
          errors: { totals: [:tax_rate] },
        )
      end

      # Validate that all required fields are present and not empty
      # @raise [ValidationError] if any required field is missing or empty
      def validate_required_fields!
        missing_fields = []

        REQUIRED_FIELDS.each do |field|
          value = instance_variable_get("@#{field}")
          # For numeric fields, check if nil or zero (zero might be valid, but nil is not)
          if value.nil?
            missing_fields << field
          elsif value.is_a?(String) && value.strip.empty?
            missing_fields << field
          end
        end

        return if missing_fields.empty?

        field_names = missing_fields.map do |field|
          case field
          when :total_amount then "total_amount (MntTotal)"
          else field.to_s
          end
        end.join(", ")

        raise Openfactura::ValidationError.new(
          "Totals validation failed: Missing required fields: #{field_names}",
          errors: { totals: missing_fields }
        )
      end
    end
  end
end
