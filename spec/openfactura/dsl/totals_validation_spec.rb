# frozen_string_literal: true

# The check is private to Documents#emit, so it is driven through it with the real Client and
# WebMock (#21): what matters is whether the request goes out.
RSpec.describe Openfactura::DSL::TotalsValidation do
  let(:issuer) { build(:issuer) }
  let(:emit_url) { "#{Openfactura::Config::SANDBOX_URL}/v2/dte/document" }
  let!(:request) do
    stub_request(:post, emit_url)
      .to_return(status: 200, body: { TOKEN: "t" }.to_json, headers: { "Content-Type" => "application/json" })
  end

  def emit(dte, validate_totals: true)
    client = Openfactura::Client.new(api_key: "test-api-key", max_retries: 0, validate_totals: validate_totals)
    client.documents.emit(dte: dte, issuer: issuer)
  end

  def dte_with(totals, type: 33, **attributes)
    build(:dte, type: type, totals: Openfactura::DSL::Totals.new(totals), **attributes)
  end

  # 100.000 + 19.000 is 119.000, not 200.000
  let(:wrong_total) { { net_amount: 100_000, tax_amount: 19_000, total_amount: 200_000, tax_rate: 19 } }

  describe "when the client does not ask for it (the default)" do
    it "emits a DTE whose totals do not add up, as the SII would accept it" do
      client = Openfactura::Client.new(api_key: "test-api-key", max_retries: 0)

      client.documents.emit(dte: dte_with(wrong_total), issuer: issuer)

      expect(request).to have_been_requested
    end
  end

  describe "MntTotal = MntNeto + IVA + MntExe" do
    it "raises before the request, with both amounts, when the total does not add up" do
      expect { emit(dte_with(wrong_total)) }.to raise_error(Openfactura::ValidationError) do |error|
        expect(error.message).to eq(
          "Totals validation failed: total_amount (MntTotal) = 200000 does not match " \
            "net_amount + tax_amount + exempt_amount (MntNeto + IVA + MntExe) = 119000",
        )
        expect(error.errors).to eq(totals: [:total_amount])
      end
      expect(request).not_to have_been_requested
    end

    it "emits when the total adds up, the exempt amount included" do
      emit(dte_with({ net_amount: 100_000, tax_amount: 19_000, exempt_amount: 5_000, total_amount: 124_000, tax_rate: 19 }))

      expect(request).to have_been_requested
    end

    it "counts a missing component as 0: a type 34 must have MntExe = MntTotal" do
      expect { emit(dte_with({ exempt_amount: 5_000, total_amount: 5_900 }, type: 34)) }
        .to raise_error(Openfactura::ValidationError, /MntTotal\) = 5900 does not match .* = 5000/)

      emit(dte_with({ exempt_amount: 5_000, total_amount: 5_000 }, type: 34))
      expect(request).to have_been_requested.once
    end

    it "has nothing to add up when only the total is given" do
      emit(dte_with({ total_amount: 2380, tax_rate: "19" }))

      expect(request).to have_been_requested
    end

    it "checks a credit note like an invoice" do
      note = dte_with(wrong_total, type: 61, references: [build(:reference)])

      expect { emit(note) }.to raise_error(Openfactura::ValidationError, /total_amount \(MntTotal\)/)
      expect(request).not_to have_been_requested
    end
  end

  describe "IVA = MntNeto × TasaIVA" do
    it "raises when the IVA is not the rate applied to the net amount, even if the total adds up" do
      totals = { net_amount: 100_000, tax_amount: 20_000, total_amount: 120_000, tax_rate: 19 }

      expect { emit(dte_with(totals)) }.to raise_error(Openfactura::ValidationError) do |error|
        expect(error.message).to eq(
          "Totals validation failed: tax_amount (IVA) = 20000 does not match " \
            "net_amount × tax_rate (MntNeto × TasaIVA 19%) = 19000",
        )
        expect(error.errors).to eq(totals: [:tax_amount])
      end
      expect(request).not_to have_been_requested
    end

    it "reports the IVA and the total together when both are wrong" do
      totals = { net_amount: 100_000, tax_amount: 20_000, total_amount: 119_000, tax_rate: 19 }

      expect { emit(dte_with(totals)) }.to raise_error(Openfactura::ValidationError) do |error|
        expect(error.errors).to eq(totals: [:tax_amount, :total_amount])
      end
    end

    # Ley 18.267 art. 21, applied to the IVA by the SII in Oficio 3.257 of 2009: fractions under
    # 50 centavos are dropped, 50 or more go up. 150 × 19% = 28,5, where rounding half up (29)
    # differs from truncating and from rounding half to even (both 28).
    it "rounds 50 centavos up to the next peso" do
      emit(dte_with({ net_amount: 150, tax_amount: 29, total_amount: 179, tax_rate: 19 }))
      expect(request).to have_been_requested.once

      expect { emit(dte_with({ net_amount: 150, tax_amount: 28, total_amount: 178, tax_rate: 19 })) }
        .to raise_error(Openfactura::ValidationError, /tax_amount \(IVA\) = 28 does not match .* = 29/)
    end

    # 33.655 × 19% = 6.394,45
    it "drops a fraction under 50 centavos" do
      emit(dte_with({ net_amount: 33_655, tax_amount: 6_394, total_amount: 40_049, tax_rate: 19 }))
      expect(request).to have_been_requested.once

      expect { emit(dte_with({ net_amount: 33_655, tax_amount: 6_395, total_amount: 40_050, tax_rate: 19 })) }
        .to raise_error(Openfactura::ValidationError, /tax_amount \(IVA\) = 6395 does not match .* = 6394/)
    end

    # No official source documents a tolerance, and the rule gives a single whole number.
    [18_999, 19_001].each do |tax|
      it "does not admit a difference of one peso: #{tax} for an IVA of 19000" do
        totals = { net_amount: 100_000, tax_amount: tax, total_amount: 100_000 + tax, tax_rate: 19 }

        expect { emit(dte_with(totals)) }.to raise_error(Openfactura::ValidationError) do |error|
          expect(error.errors).to eq(totals: [:tax_amount])
        end
        expect(request).not_to have_been_requested
      end
    end

    it "accepts a rate with decimals" do
      emit(dte_with({ net_amount: 1_000, tax_amount: 195, total_amount: 1_195, tax_rate: "19.5" }))

      expect(request).to have_been_requested
    end

    it "says the rate is a percentage when it was given as a fraction" do
      totals = { net_amount: 100_000, tax_amount: 19_000, total_amount: 119_000, tax_rate: 0.19 }

      expect { emit(dte_with(totals)) }
        .to raise_error(Openfactura::ValidationError, /TasaIVA 0\.19%\) = 190; tax_rate is a percentage, such as 19, not 0\.19/)
    end

    it "does not check the IVA without a rate" do
      emit(dte_with({ net_amount: 100_000, tax_amount: 20_000, total_amount: 120_000 }))

      expect(request).to have_been_requested
    end

    [0, 100.5, 1900, -19, "abc"].each do |rate|
      it "rejects #{rate.inspect} as a rate: it is not a percentage above 0 and up to 100" do
        totals = { net_amount: 100_000, tax_amount: 19_000, total_amount: 119_000, tax_rate: rate }

        expect { emit(dte_with(totals)) }.to raise_error(Openfactura::ValidationError) do |error|
          expect(error.message).to include("tax_rate (TasaIVA) must be a percentage above 0 and up to 100")
          expect(error.errors).to eq(totals: [:tax_rate])
        end
      end
    end

    it "accepts a rate of exactly 100" do
      emit(dte_with({ net_amount: 1_000, tax_amount: 1_000, total_amount: 2_000, tax_rate: 100 }))

      expect(request).to have_been_requested
    end
  end

  describe "documents it cannot judge" do
    # 43 subtracts commissions and admits negatives, 46 subtracts the IVA withheld, and exports can
    # have a total of 0: for these MntNeto + IVA + MntExe is not the whole formula.
    [43, 46, 110].each do |type|
      it "does not check type #{type}" do
        emit(dte_with(wrong_total, type: type))

        expect(request).to have_been_requested
      end
    end

    # The gem cannot send a Totales field outside the three-term formula today. When it can, the
    # check must stand down instead of reporting a correct total as wrong.
    it "does not check Totales that carry a field the formula does not know" do
      totals = Openfactura::DSL::Totals.new(wrong_total)
      allow(totals).to receive(:to_api_hash).and_wrap_original { |original| original.call.merge(ImptoReten: []) }

      emit(build(:dte, totals: totals))

      expect(request).to have_been_requested
    end
  end
end
