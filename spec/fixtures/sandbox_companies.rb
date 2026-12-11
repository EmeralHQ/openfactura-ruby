# frozen_string_literal: true

require "yaml"

# The two demo companies Open Factura publishes for its sandbox (Haulmer and Hosty), for the
# integration specs. Test scaffolding: it lives under spec/ so it is not shipped with the gem, and
# the data, keys included, comes from sandbox_companies.yml next to this file (#19).
module Openfactura
  module SandboxCompanies
    DATA = YAML.load_file(File.expand_path("sandbox_companies.yml", __dir__), symbolize_names: true)
      .fetch(:companies).freeze

    class << self
      # @param name [Symbol, String] :haulmer or :hosty
      # @return [Hash] company data, with :apikey and :issuer
      def [](name)
        DATA.fetch(name.to_s.downcase.to_sym) do
          raise ArgumentError, "Unknown company: #{name}. Available: #{DATA.keys.join(", ")}"
        end
      end

      # Configures the facade's default client with the company's API key.
      def configure_with(company_name, environment: :sandbox)
        company = self[company_name]
        Openfactura.configure do |config|
          config.api_key = company[:apikey]
          config.environment = environment
        end
        company
      end

      def all
        DATA
      end
    end
  end
end
