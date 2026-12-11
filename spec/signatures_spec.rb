# frozen_string_literal: true

require "rbs"

# sig/openfactura.rbs ships with the gem, and nothing else checks it against the code: that is how it
# ended up covering only Config (#22). This spec fails when a public method has no signature, or
# when a signature outlives the method it describes.
RSpec.describe "sig/openfactura.rbs" do
  # Rails integration (the Railtie and the install generator), loaded only under Rails.
  UNTYPED_CONSTANTS = [:Railtie, :Generators].freeze

  let(:builder) do
    loader = RBS::EnvironmentLoader.new
    loader.add(library: "date")
    loader.add(library: "logger")
    loader.add(path: Pathname(File.expand_path("../sig", __dir__)))
    RBS::DefinitionBuilder.new(env: RBS::Environment.from_loader(loader).resolve_type_names)
  end

  LIB = File.expand_path("../lib", __dir__)

  # Only what the gem defines counts: spec fixtures (SandboxCompanies) and methods that HTTParty
  # adds to Client are not the gem's API.
  def in_lib?(location)
    location&.first&.start_with?(LIB)
  end

  # Every public class and module under Openfactura. Private constants (ErrorPayload) are not listed
  # by #constants, and const_get makes Zeitwerk load the rest.
  def public_modules(namespace = Openfactura)
    (namespace.constants - UNTYPED_CONSTANTS).filter_map do |name|
      value = namespace.const_get(name)
      value if value.is_a?(Module) && in_lib?(namespace.const_source_location(name))
    end.flat_map { |mod| [mod, *public_modules(mod)] }.uniq
  end

  def type_name(mod)
    RBS::TypeName.parse("::#{mod.name}")
  end

  def declared?(mod)
    builder.env.module_class_entry(type_name(mod))
  end

  # The gem's public modules, plus the root module itself.
  let(:modules) { [Openfactura, *public_modules] }

  it "has a signature for every public method" do
    missing = modules.flat_map do |mod|
      instance = mod.is_a?(Class) ? mod.public_instance_methods(false) : []
      instance = instance.select { in_lib?(mod.instance_method(_1).source_location) }
      singleton = mod.singleton_methods(false).select { in_lib?(mod.method(_1).source_location) }
      next (instance.map { "#{mod}##{_1}" } + singleton.map { "#{mod}.#{_1}" }) unless declared?(mod)

      typed_instance = mod.is_a?(Class) ? builder.build_instance(type_name(mod)).methods.keys : []
      typed_singleton = builder.build_singleton(type_name(mod)).methods.keys
      (instance - typed_instance).map { "#{mod}##{_1}" } + (singleton - typed_singleton).map { "#{mod}.#{_1}" }
    end

    expect(missing).to be_empty, "public methods without a signature: #{missing.join(", ")}"
  end

  it "declares no method the code does not define" do
    stale = modules.select { declared?(_1) }.flat_map do |mod|
      own = ->(definition) { definition.methods.select { |_, m| m.implemented_in == type_name(mod) }.keys }

      instance = mod.is_a?(Class) ? own.call(builder.build_instance(type_name(mod))) - [:initialize] : []
      singleton = own.call(builder.build_singleton(type_name(mod))) - [:new]

      instance.reject { mod.public_method_defined?(_1) }.map { "#{mod}##{_1}" } +
        singleton.reject { mod.respond_to?(_1) }.map { "#{mod}.#{_1}" }
    end

    expect(stale).to be_empty, "signatures without a method: #{stale.join(", ")}"
  end
end
