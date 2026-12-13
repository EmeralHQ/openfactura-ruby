# frozen_string_literal: true

require_relative "../error"

module Openfactura
  module DSL
    # Opt-in arithmetic check of a DTE's Totales. `Documents#emit` runs it before the request when
    # its client was built with `validate_totals: true` (#17).
    #
    # It is off by default because the SII does not reject a DTE over its arithmetic, only over
    # missing or malformed fields: a wrong total is accepted and has to be corrected with a credit
    # or debit note. That makes this the only local defense, and also means a check stricter than
    # the SII must be something the caller asks for.
    #
    # It reads the Totales hash `Dte#to_api_hash` produced, so it compares the amounts that are
    # actually sent, already validated as numeric and converted.
    module TotalsValidation
      # Types whose MntTotal is exactly MntNeto + IVA + MntExe with the fields the gem models
      # (formato DTE §4.5.a has nine more terms). Left out on purpose: 43 subtracts commissions, 46
      # subtracts the IVA withheld, and 110/111/112 are in a foreign currency and can have a total
      # of 0. A type added to Dte::VALID_DTE_TYPES is not checked until it is listed here.
      CHECKED_TYPES = [33, 34, 52, 56, 61].freeze

      # Every Totales key the check knows how to read. When Totals learns to send another one
      # (ImptoReten, comisiones…), MntTotal stops being the sum of three terms, so a Totales hash
      # with any other key is left unchecked instead of being reported as wrong.
      UNDERSTOOD_KEYS = [:MntTotal, :MntNeto, :IVA, :MntExe, :TasaIVA, :MontoPeriodo, :VlrPagar].freeze

      MAX_TAX_RATE = 100

      private

      # @param type [Integer] DTE type (TipoDTE)
      # @param totals [Hash] Totales in API format, as produced by Totals#to_api_hash
      # @raise [ValidationError] naming every amount that does not add up, with both values
      def validate_totals!(type, totals)
        return unless CHECKED_TYPES.include?(type) && (totals.keys - UNDERSTOOD_KEYS).empty?

        problems = { tax_rate: tax_rate_problem(totals) }
        problems[:tax_amount] = tax_amount_problem(totals) unless problems[:tax_rate]
        problems[:total_amount] = total_amount_problem(totals)
        problems.compact!
        return if problems.empty?

        raise Openfactura::ValidationError.new(
          "Totals validation failed: #{problems.values.join("; ")}",
          errors: { totals: problems.keys },
        )
      end

      # MntTotal = MntNeto + IVA + MntExe, a missing one counting as 0. With none of the three
      # there is nothing to add up.
      def total_amount_problem(totals)
        components = totals.values_at(:MntNeto, :IVA, :MntExe)
        return if components.none?

        sum = components.compact.sum
        return if totals[:MntTotal] == sum

        "total_amount (MntTotal) = #{totals[:MntTotal]} does not match " \
          "net_amount + tax_amount + exempt_amount (MntNeto + IVA + MntExe) = #{sum}"
      end

      # IVA = MntNeto × TasaIVA / 100 in whole pesos, when the three are present.
      #
      # The formato DTE gives the formula but not the rounding. That comes from Ley 18.267 art. 21
      # (fractions under 50 centavos are dropped, 50 or more go up), which the SII applies to the
      # IVA of an invoice in Oficio 3.257 of 2009. It yields a single whole number and no official
      # source documents a tolerance, so the IVA must match to the peso. Rational keeps a rate
      # with decimals (19.5) exact.
      def tax_amount_problem(totals)
        net, tax, rate = totals.values_at(:MntNeto, :IVA, :TasaIVA)
        return unless net && tax && rate

        expected = (net * Rational(rate) / 100).round(half: :up)
        return if tax == expected

        problem = "tax_amount (IVA) = #{tax} does not match net_amount × tax_rate (MntNeto × TasaIVA #{rate}%) = #{expected}"
        # The usual cause of a rate below 1: the fraction was passed instead of the percentage.
        problem += "; tax_rate is a percentage, such as 19, not 0.19" if Rational(rate) < 1
        problem
      end

      # TasaIVA is a percentage: above 0 and up to 100.
      def tax_rate_problem(totals)
        rate = totals[:TasaIVA]
        return unless rate

        value = Rational(rate, exception: false)
        return if value&.positive? && value <= MAX_TAX_RATE

        "tax_rate (TasaIVA) must be a percentage above 0 and up to #{MAX_TAX_RATE}, got #{rate.inspect}"
      end
    end
  end
end
