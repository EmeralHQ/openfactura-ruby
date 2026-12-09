# frozen_string_literal: true

require "simplecov"
SimpleCov.start do
  skip "/spec/"
  # version.rb is loaded by the gemspec during bundler/setup, before SimpleCov starts,
  # so its coverage can never be measured here — filter it out to keep the report honest.
  skip "lib/openfactura/version.rb"

  group "DSL", "lib/openfactura/dsl"
  group "Resources", "lib/openfactura/resources"
  group "Rails", %w[lib/openfactura/railtie.rb lib/generators]

  # Coverage gate: on CI the suite fails if line coverage drops below this floor, so new code
  # must ship with the tests that keep it here. It is CI-only so a local single-file run
  # (which naturally reports low coverage) is not blocked. Raise the floor as coverage
  # improves; do not lower it.
  minimum_coverage line: 97 if ENV["CI"]
end

require "bundler/setup"
require "openfactura"
require "webmock/rspec"
require "factory_bot"

RSpec.configure do |config|
  # Enable flags like --only-failures and --next-failure
  config.example_status_persistence_file_path = ".rspec_status"

  # Integration specs hit the real sandbox and need credentials, so they stay out
  # of the default suite. Opt in with RUN_INTEGRATION=1 or `--tag integration`.
  unless ENV["RUN_INTEGRATION"]
    config.filter_run_excluding :integration
  end

  # Disable RSpec exposing methods globally on `Module` and `main`
  config.disable_monkey_patching!

  config.expect_with :rspec do |c|
    c.syntax = :expect
  end

  # FactoryBot configuration
  config.include FactoryBot::Syntax::Methods

  config.before(:suite) do
    FactoryBot.find_definitions
  end

  # WebMock configuration
  # Allow real HTTP connections only for integration tests
  config.before(:each) do |example|
    unless example.metadata[:integration]
      WebMock.disable_net_connect!(allow_localhost: true)
      # Client backs off with Kernel.sleep between retries of a 429/5xx: no unit spec waits for real.
      # Specs that care about the delay assert on this stub.
      allow(Kernel).to receive(:sleep)
    end
  end

  # Integration tests configuration
  config.before(:each, :integration) do
    # Allow real HTTP connections for integration tests
    WebMock.allow_net_connect!

    # Reset Openfactura configuration before each integration test
    Openfactura.reset!
  end

  config.after(:each, :integration) do
    # Reset Openfactura configuration after each integration test
    Openfactura.reset!

    # Re-enable WebMock for other tests
    WebMock.disable_net_connect!(allow_localhost: true)
  end
end

# Helper module to check if API is available
module RSpec
  module Support
    module Helpers
      def self.api_available?
        begin
          # Temporarily allow net connections for availability check
          WebMock.allow_net_connect!
          require "net/http"
          require "uri"
          uri = URI.parse("https://dev-api.haulmer.com")
          http = Net::HTTP.new(uri.host, uri.port)
          http.use_ssl = true
          http.open_timeout = 5
          http.read_timeout = 5
          http.head("/")
          true
        rescue StandardError
          false
        ensure
          # Re-enable WebMock blocking after check
          WebMock.disable_net_connect!(allow_localhost: true)
        end
      end
    end
  end
end

# Load support files
Dir[File.join(__dir__, "support", "**", "*.rb")].sort.each { |f| require f }
