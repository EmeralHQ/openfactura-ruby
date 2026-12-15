# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.2.0] - 2026-12-14

### Added
- **Opt-in check that the totals add up before emitting.** With `validate_totals: true` (new
  `Client.new` keyword and `Openfactura.configure` setting, default `false`), `documents.emit`
  raises `Openfactura::ValidationError` before the request when `MntTotal` is not
  `MntNeto + IVA + MntExe`, or when `IVA` is not `MntNeto × TasaIVA / 100` rounded to the peso (50
  centavos or more go up, Ley 18.267 art. 21; no tolerance). The SII accepts a DTE whose arithmetic is
  wrong, and the API only rejects it (`OF-10`) beyond a tolerance: it emitted an IVA one peso off
  and a total up to three pesos off (sandbox, 2026-12-13). The only fix afterwards is a credit or
  debit note. The check is exact and runs before the request; it is off by default because it is
  stricter than the SII and the API. It runs on types 33, 34, 52, 56 and
  61, where that sum is the whole formula for what the gem can send, and skips 43, 46 and exports.
  No change in behavior unless enabled (#17)
- **References (`Referencia`), so the gem can emit credit and debit notes.** `Dte` takes
  `references:`, an array of `Openfactura::DSL::Reference` objects or hashes (`line_number`,
  `document_type`, `folio`, `date`, `code`, `reason` → `NroLinRef`, `TpoDocRef`, `FolioRef`,
  `FchRef`, `CodRef`, `RazonRef`). `Reference::VOID`, `CORRECT_TEXT` and `CORRECT_AMOUNTS` name the
  CodRef values 1, 2 and 3. Before, a note 56/61 built with the gem had no way to carry a reference
  and the API rejected it with `OF-10.1` "Debe tener datos referencia" (verified on the sandbox on
  2026-12-11). Notes (56, 61, 111, 112) without references, or with a reference without `code`, now
  raise `Openfactura::ValidationError` before the request. This is stricter, but no note that worked
  stops working: the API rejects 56/61 without a reference, and the SII requires one in 111/112 too
- `sig/openfactura.rbs` now covers the whole public API: the facade, `Client`, the DSL classes
  (`Documents`, `Organizations`, `Dte`, `Receiver`, `Issuer`, `DteItem`, `Totals`), the resources
  and the error hierarchy, with `DocumentError < Error`. It used to cover only `Config` and `Client`.
  Values that come straight from the API stay `untyped`. A new spec fails when a public method has
  no signature or a signature has no method, so the file cannot fall behind the code again (#22)
- Shared Emeral workflow skills for Claude Code: `branch-strategy`, `release` and `commit`
- Branching strategy doc (`docs/BRANCHING_STRATEGY.md`) and pull request template
- GitHub Actions CI (`.github/workflows/ci.yml`): RSpec on Ruby 3.3, 3.4 and 4.0, RuboCop, and a
  gem build that installs and loads the packaged `.gem` with runtime dependencies only. It also runs
  weekly on `main`, so a dependency release that breaks the suite shows up without a PR
- CI job `Test (minimum dependencies)`: runs the suite on Ruby 3.3 with every runtime dependency at
  the lowest version the gemspec allows (httparty 0.24.3, dry-configurable 1.0.0, zeitwerk 2.6.0,
  base64 0.2.0 today). `Gemfile.minimum` reads the floors from the gemspec, so a floor set too low
  fails CI instead of a consumer's app. Development-only change
- Dependabot for `github-actions` and `bundler`
- Test coverage measurement with SimpleCov and a 97% line-coverage gate enforced on CI. Line
  coverage raised from ~89% to ~98.5%, mainly across the HTTP client's error paths (429/500/timeout,
  PUT/DELETE, logging), the `ApiError`/`parse_error_body` message formatting, DSL validation-error
  messages, and the Rails install generator. Development-only change: no runtime or public API impact
- FactoryBot factories for the DSL classes (`receiver`, `issuer`, `dte_item`, `totals`, `dte`) under
  `spec/factories/`, so specs build test data with `build(:dte)` instead of repeating literals
- `.agents/setup` for Amp orbs: installs Ruby and the Gemfile's gems so a fresh orb can run
  `rspec`, `rubocop` and `rake build` straight away. Development-only change
- `DocumentError#token`: on `OF-06` (an `Idempotency-Key` reused within 24 hours) the API returns
  the token of the DTE it already emitted, and the gem used to drop it. A retry after a lost
  response can now recover that document with `find_by_token` instead of leaving it without a
  record or emitting a second one after the key expires. `#to_h` includes `:token` when present;
  it is `nil` on every other error (#42). The token is read from `error.token`, where the docs put
  it, and from a `details` entry `{ "field": "token", "issue": "<token>" }`, which is where the
  sandbox actually sends it (verified on 2026-12-09)
- **Retries on `429` and `5xx`, on by default. Breaking (changes a default).** The client used to fail
  on the first `429`, although the API limits callers to 3 requests per second and 100 per minute.
  It now retries a `429` or `5xx` up to `max_retries` times (new `Client.new` keyword and
  `Openfactura.configure` setting, default `2`, `0` disables it) and then raises the original
  `RateLimitError`/`ServerError`. On a `429` it waits the seconds the message asks for
  (`"Try again in X seconds"`, the API sends no `Retry-After` header); otherwise it backs off
  exponentially with jitter. A `GET` is always retried; a `POST` only when it sends an
  `Idempotency-Key`, which `documents.emit` always does, so a retried emission gets `OF-06` and the
  token of the DTE already emitted instead of a second folio. `400`/`401`/`404` and transport
  failures are not retried. **Migration**: applications with their own retry around these errors
  should pass `max_retries: 0`, or attempts multiply (#14)

### Changed
- `Receiver#contact` (`Contacto`) is optional. The SII makes it optional in every DTE type and the
  API accepts documents without it (verified on the sandbox on 2026-12-12 with types 33, 34, 56 and
  61), but the gem raised `ValidationError` when it was missing, so it rejected valid documents. A
  blank `contact` is now left out instead of sent as `Contacto: ""`, and a long one is truncated to
  the 80 characters the SII allows. `Receiver::REQUIRED_FIELDS` no longer lists `:contact`
- The `DSL::Documents` and `DSL::Organizations` specs drive the real `Client` through WebMock instead
  of an `instance_double(Client)`. They now assert the JSON body, headers and query that actually
  travel, and answer with bodies shaped like the API's, parsed with String keys. With the double,
  a header that never left, a body sent as a form or a dropped query left the suite green. The 400
  spec also asserts `status_code` and `response_body`, the regression of #8. Development-only
  change (#21)
- The README and the `@return` of `organizations.documents` now say it returns the API's JSON with
  String keys (`result["documentos"]`). They showed Symbol keys, which only the old spec double
  returned; the method itself is unchanged (#21)
- **`DocumentQueryResponse#has_document?` is now `#document?` and `DocumentError#has_details?` is
  now `#details?`. Breaking.** Idiomatic Ruby predicate names; the old names are gone, with no
  deprecated alias. **Migration**: rename the calls. Code that checks
  `respond_to?(:has_details?)` before calling it now silently skips the branch (#20)
- `Receiver#to_api_hash` compacts its hash like `Issuer` and `DteItem`. No change to the JSON sent:
  all six receiver fields are required, so none of them can be `nil` there (#20)
- **`Openfactura::Client` is now per-instance and self-contained. Breaking.** It takes its options as
  keyword arguments — `Client.new(api_key:, environment:, timeout:, logger:, api_base_url:)` — instead
  of reading `Openfactura::Config`, and it is frozen once built. Nothing is consulted at request time,
  so two clients with different keys are fully independent and a client is safe to share across
  threads. Each client exposes its own `#documents` and `#organizations`, which makes multi-tenant
  applications possible:
  ```ruby
  client = Openfactura::Client.new(api_key: tenant.key, environment: :production)
  client.documents.emit(dte: dte, issuer: issuer)
  ```
  **Migration**: `Client.new` no longer accepts a config object. `Client.new` → `Client.new(api_key: …)`;
  `client.config` is gone, replaced by the readers `#api_key`, `#environment`, `#timeout`, `#logger`
  and `#base_url`. Consumers using the `Openfactura.configure` + `Openfactura.documents` facade —
  including the Rails initializer the generator writes — need no changes (#11, absorbs #6).
  The constructor validates its options and raises `Openfactura::ValidationError` for a blank
  `api_key`, an `environment` other than `:sandbox`/`:production` (as a Symbol or String), or a
  `timeout` that is not a positive Integer or Float. A `nil` environment or timeout takes the default
- Changing the configuration now rebuilds the default client. It used to be memoized on first use,
  so every `configure` after the first request was silently ignored and the SDK kept using the old
  API key with no indication. The facade compares `Config` with the options its client was built
  from on every call, so a single setting assigned outside `configure`
  (`Openfactura.config.timeout = 60`) takes effect too. The default client is built under a mutex,
  so concurrent calls cannot each construct one
- `Openfactura::Config` survives as the source of defaults for the facade's default client only; it
  is read only by the facade, and a client never reads it after construction. Its public accessors
  are unchanged, plus a new `Config.to_client_options`. `Config::ENVIRONMENT_URLS` is now the
  single environment → base URL lookup table shared with `Client`
- Expanded `CLAUDE.md` with testing, RuboCop, backward-compatibility and secret-handling rules. It
  no longer claims the gem is already on RubyGems: the first public release is `0.2.0`
- Integration specs no longer run in the default `bundle exec rspec` suite. They hit the real
  sandbox and need credentials; opt in with `RUN_INTEGRATION=1` or `--tag integration`
- RuboCop now follows the Shopify Ruby style guide (`rubocop-shopify`) instead of Omakase Rails
  (`rubocop-rails-omakase`). Development-only change: no runtime behaviour or public API is affected
- Development dependencies moved from the gemspec to the `Gemfile`, as the Shopify guide's
  `Gemspec/DevelopmentDependencies` requires. The gem's runtime dependencies are unchanged
- **Minimum Ruby raised to 3.3** (`required_ruby_version >= 3.3.0`, was `>= 3.1.0`). Ruby 3.1 and
  3.2 are both end-of-life. **Breaking for consumers still on 3.1/3.2**; with the gem in `0.x` this
  ships as a minor bump (next release: `0.2.0`)
- Development dependencies upgraded to SimpleCov 1.3 (from 0.22) and WebMock 4.4 (from 3.x). The
  SimpleCov config uses the 1.x names `skip` and `group` instead of the deprecated `add_filter` and
  `add_group`. Development-only change: no runtime or public API impact

### Removed
- **`include HTTParty` in `Client`, and with it the class-level methods it added (`Client.get`,
  `Client.post`, `Client.default_options`, `Client.base_uri`, `Client.headers`…). Breaking.** The
  client stopped using them in #11 and dispatches through `HTTParty`'s module functions with
  per-instance options. They were left as public API that sent requests without the instance's API
  key or base URL, and as the class-level state behind the cross-tenant key leak of #6.
  **Migration**: build a client and call its instance methods (`Client.new(api_key: ...).get(path)`)
- **`Client#put` and `Client#delete`. Breaking.** No endpoint used them, and unlike `#post` they did
  not serialize a hash body to JSON (#20)
- **`Openfactura::SandboxCompanies` is no longer part of the gem. Breaking.** It embedded the
  sandbox API keys in `lib/` and shipped them to every consumer. They are Open Factura's public
  demo keys, so nothing leaked, but production code is no place for credentials or test
  scaffolding. The module now lives in `spec/fixtures/sandbox_companies.rb`, reading its data from
  `spec/fixtures/sandbox_companies.yml`, for the integration specs only. **Migration**: configure
  the sandbox with `Openfactura.configure { |c| c.api_key = ...; c.environment = :sandbox }`, taking
  the demo key from the README or Open Factura's docs (#19)
- `rubocop-rails` and `rubocop-rails-omakase` development dependencies, unused after the style change
- **`Openfactura.parse_error_body` is no longer public. Breaking.** It was an internal helper that
  leaked into the root namespace. Error bodies are now read by a single internal parser shared by
  `Client`, `ApiError`, `DocumentError` and `Documents#emit`, which each carried their own copy of
  that logic. Error messages keep their shape. **Migration**: read the body from
  `ApiError#response_body` and parse it yourself (#18)

### Fixed
- `DocumentError#error_description` described sub-codes such as `OF-10.1`, which the API returns for
  field validations (verified on the sandbox on 2026-12-11), as "Unknown error code". A sub-code is
  now described by its base code (`OF-10.1` → "Validación de Campos"). `#code` still returns the
  sub-code verbatim, and the new `DocumentError#base_code` returns the code without it (`"OF-10"` for
  both `OF-10` and `OF-10.1`), so a `case` on the error does not let a sub-code fall through. The
  OF-06 recovery example in the README now compares `base_code`
- **Amounts that are not numbers now raise `ValidationError`. Breaking.** `DteItem` (`quantity`,
  `price`, `amount`) and `Totals` (`total_amount`, `net_amount`, `tax_amount`, `exempt_amount`,
  `period_amount`, `amount_to_pay`) converted their values with `to_i`/`to_f`, so `"abc"` became
  `0` and `"12abc"` became `12`, and the DTE went out with that amount without a word. The SII
  accepts wrong amounts, so the only fix was a credit note. `to_api_hash` now raises
  `Openfactura::ValidationError` naming every invalid field and its value
  (`amount (MontoItem) is not numeric: "abc"`), with `errors: { dte_item: [:amount] }`.
  Numbers (`Integer`, `Float`, `BigDecimal`…) and numeric Strings (`"119000"`, `"48297.9"`,
  `"-500"`) are still accepted, and so is `0`. **Migration**: input that used to pass silently,
  such as `""` for an optional amount or a value with thousands separators, must now be a number
  or `nil` (#15)
- **Amounts with decimals now raise `ValidationError` instead of being truncated. Breaking.**
  `Totals` (`total_amount`, `net_amount`, `tax_amount`, `exempt_amount`, `period_amount`,
  `amount_to_pay`) and `DteItem#amount` converted their values with `to_i`, so `1190.5` went out as
  `1190`, and so did `0.57 * 100`, which is `56.99999999999999` as a `Float` and went out as `56`.
  They must now be whole numbers (`1190`, `1190.0`, `"1190"`); anything else raises
  `total_amount (MntTotal) must be a whole number: 1190.5`. The gem does not round for you: how to
  round is the caller's decision. The API answers `OF-08` to an amount with decimals (verified on
  the sandbox on 2026-12-13 with type 33), which the truncation hid; the gem applies the rule to
  every DTE type, exports included. **Migration**: round amounts before building the document (#64)
- **`DteItem#quantity` and `#price` are sent with up to 6 decimals instead of being rounded to 2.
  Breaking (changes the JSON sent).** `QtyItem` and `PrcItem` admit 6 decimals in the SII format and
  in the API, but the gem rounded them to 2: a quantity of `0.004` went out as `0.0`, `0.005` as
  `0.01`, and a line computed with more precision no longer matched its own `MontoItem`, which the
  API rejects with `OF-10` once the difference is more than one peso. They now go out as given: the
  API emits `1.234567` × `1000.123456` intact (verified on the sandbox on 2026-12-13). A value with
  more than 6 decimals raises `quantity (QtyItem) has more than 6 decimals: 1.2345678` instead of
  being rounded (the API answers `OF-08` to it), and so does `Float` noise such as `0.1 + 0.2`. A
  value with more than 14 significant digits is rejected too: the API accepts it and rounds the
  rest off in the DTE (`123456789.123456` is emitted as `123456789.12346`). **Migration**: values
  with up to 2 decimals are sent exactly as before; round the rest with `.round(6)` (#65)
- **`Totals#tax_rate` is validated. Breaking.** It was sent as `TasaIVA` exactly as written:
  `0.19`, `"abc"`, `"19%"`, `-19` and `1900` all reached the SII. It must now be a percentage from 1
  to 100 with up to 2 decimals, as a number or a numeric String, or `to_api_hash` raises
  `Openfactura::ValidationError`. A rate below 1 is rejected because it is all but certainly the
  fraction passed for the percentage (`0.19` for `19`). `19`, `19.0`, `"19"` and `19.5` are sent as
  before; a `BigDecimal` rate, which used to go out as `"0.195e2"`, is now sent as `"19.5"`, and
  spaces around a String rate are dropped. This is a format check: the API decides which rate is
  in force and today answers `OF-10` to any other than `19` (verified on the sandbox on
  2026-12-13). **Migration**: pass the percentage (#66)
- **RUTs are validated before sending. Breaking.** A malformed RUT, or one with the wrong check
  digit, used to travel to the SII and fail there with an opaque error after the call was spent.
  `Receiver#to_api_hash` and `Issuer#to_api_hash` now raise `Openfactura::ValidationError` unless
  `rut` is the body, a hyphen and the check digit without dots (`76795561-8`), the body is between
  100.000 and 99.000.000, and the check digit (`0`-`9` or `K`, either case) matches by modulo 11.
  The message gives the expected check digit:
  `rut (RUTRecep) has an invalid check digit (expected 1, got 2)`. `55555555-5`, the SII's RUT for
  foreign receivers, is valid. **Migration**: format RUTs without dots before passing them, and
  validate them where users enter them, since an invalid one now fails locally (#16)
- `find_by_token` now understands the responses the API actually returns (#47). With
  `value: "json"` the API nests the DTE under `"json"`, in SII keys and with every value as a
  String; the gem looked for flat keys, so `#folio` and most of `#document` were `nil`. It now maps
  `Encabezado` to `Document` (`folio`, `type`, `issuer_rut`, `receiver_rut`, `amount`, `tax_amount`,
  `created_at`) and turns the numbers into Integers, so `#folio` has the same type as on a `pdf`
  query. With `value: "status"` the API answers `{ "estado": "Aceptado", ... }` and `#status` was
  that Hash converted to a String; it is now `"Aceptado"`. This also makes the `OF-06` recovery
  example in the README work against the real API
- An error body that is valid JSON but not an object, such as `"Unauthorized"` or `[1,2]`, made the
  client raise `TypeError` instead of the typed error for the status (`AuthenticationError`,
  `ApiError`…). It now raises the typed error with the raw body as its message. Likewise, an OF-xx
  `details` entry that is not a `{ field, issue }` object no longer makes `ApiError#to_s` or
  `DocumentError.new` raise `TypeError`: it is shown as is, and `DocumentError#details` keeps it as
  `{ issue: "…" }` (#18)
- `find_by_token` now escapes the token before putting it in the request path. A token holding
  `/`, `?` or `#` could point the request at a different endpoint; real tokens (hex strings) are
  unaffected
- `base64` is now declared as a runtime dependency. `lib/` requires it for the `decode_pdf`,
  `decode_xml`, `decode_stamp`, `decode_logo` and `decode_cedible` helpers, but it stopped being a
  Ruby default gem in 3.4 (it is now *bundled*), so on Ruby 3.4+ outside Bundler those calls could
  raise `LoadError` at runtime. The seven `require "base64"` calls buried inside method bodies were
  also hoisted to the top of the two files that use it, so a missing dependency fails at load time
  instead of halfway through a document download (#13)
- The published gem no longer ships development-only files. `spec.files` rejected `test/` and
  `features/` (Bundler's default), but this repo uses `spec/`: the packaged `.gem` carried 32 spec
  files, 15 Claude skill files, `CLAUDE.md`, `Rakefile` and the linter configs against only 22 files
  of `lib/`. The package went from 79 files to 26 — `lib/`, `sig/`, README, CHANGELOG and licence.
  No runtime or public API impact; consumers just stop downloading ~2/3 of the archive
- RuboCop never loaded its configuration: `rubocop-rails-omakase` ships a config file with no
  loadable Ruby, so `require:` raised `LoadError` and every run aborted. Now uses `inherit_gem`,
  and the 84 layout offenses it had been hiding are corrected
- `Gemfile.lock` is no longer versioned. It pinned `zeitwerk`, `activesupport`, `multi_xml` and
  `erb` to versions requiring Ruby >= 3.2, which made `bundle install` fail on Ruby 3.1 even
  though the gemspec promises `>= 3.1.0`. Each Ruby version now resolves its own set
- Dead code surfaced by the stricter style guide, with no behaviour change: a redundant
  `DocumentQueryResponse#document` that re-defined the reader already provided by `attr_accessor`,
  and a no-op constant reference in `Config.validate!`
- `Client#request` no longer swallows typed API errors: the generic `rescue StandardError` was
  catching the base `ApiError` raised for 400 and other unmapped statuses and re-wrapping it as
  `"Request failed: …"`, discarding `status_code` and `response_body`. It now re-raises any
  `Openfactura::ApiError` untouched, so those two accessors are populated on every API error.
  **Breaking (minor)**: the error message for those statuses no longer carries the
  `"Request failed: "` prefix. **Migration**: code that matched that prefix should match on the
  error class or on `status_code` instead
- `Client#request` no longer swallows programming errors. A blanket `rescue StandardError` turned
  **any** bug inside the gem — a `NoMethodError`, a `TypeError` — into a fake
  `ApiError("Request failed: …")`, so callers rescued it as a network problem while the real
  backtrace was lost. Only transport failures are translated now: timeouts stay
  `ApiError("Request timeout: …")` and connection failures (DNS, TLS, refused/reset connections)
  become `ApiError("Connection failed: …")`, both keeping the original exception as `#cause`.
  Everything else propagates untouched. **Behaviour change**: code that rescued
  `Openfactura::ApiError` to catch *all* failures will now see genuine bugs surface as themselves —
  which is the point (#12)
- `DocumentError` now inherits from `Openfactura::Error` instead of `StandardError`, so
  `rescue Openfactura::Error` catches DTE business errors alongside the rest of the hierarchy
  (`ApiError`, `ValidationError`…). Its public API (`#code`, `#details`, `#details_for_field`,
  `#error_fields`, `#to_h`, `#to_s`) is unchanged; code that rescued `StandardError` still works.
  **Breaking (minor)**: a `rescue Openfactura::Error` placed before a `rescue DocumentError` now
  catches DTE errors too. **Migration**: rescue `DocumentError` first (#10)
- The OF-xx → `DocumentError` mapping in `emit` (`#code`, `#details`) is now proven end-to-end: with
  the 400 response body preserved, a business error now reliably raises `DocumentError` with its
  code. Added a real-HTTP regression spec (real `Client` + WebMock) since the prior test mocked the
  client and hid the gap

### Security
- `Client#inspect` no longer shows the API key. The default `inspect` printed every instance
  variable, the key and the `apikey` header included, wherever a client was inspected: the Rails
  console, `pp`, debug logs, and the `inspect` of `client.documents` and `client.organizations`.
  It now shows only the environment and base URL, with the key as `[FILTERED]`
- Multi-tenant API key isolation: `Client` no longer configures the connection through shared
  class-level HTTParty state (`self.class.base_uri`/`headers`). Each client now holds its own
  immutable per-instance options and dispatches through HTTParty's module functions, so two clients
  built with different API keys can no longer clobber each other — a client can no longer emit DTEs
  under another tenant's credentials. Public methods (`get`/`post`/`put`/`delete`) are unchanged (#6)
- The API key and DTE body are no longer written to logs. `log_request` used to dump the full
  request options — including the `apikey` header and the DTE payload with real RUTs and amounts —
  at debug level; it now logs only method, path and non-sensitive headers, with the apikey redacted
  to `[FILTERED]` and the request body never logged (#7)
- The `httparty` runtime dependency now requires `>= 0.24.3, < 1.0` (was `~> 0.21`). Versions before
  0.24.0 are affected by CVE-2025-68696 (SSRF that can leak API keys when a request path is an absolute
  URL); the gem's own requests always build `base_url + "/v2/..."`, so they were not exposed, but the
  floor keeps a consumer's resolution, and `bundler-audit`, off the vulnerable range. Versions before
  0.24.3 also break with json 3.x: they pass the removed `quirks_mode:` option to `JSON.parse`, so
  every JSON response from the API raised `ArgumentError`

## [0.1.0] - 2025-11-10

### Added
- Initial release of Open Factura Ruby SDK
- DSL interface for interacting with Open Factura API v2
- Support for DTE (Electronic Tax Document) emission
- Object-oriented DTE creation with `Dte`, `Receiver`, `DteItem`, `Totals`, and `Issuer` classes
- Support for all DTE types (33, 34, 43, 46, 52, 56, 61, 110, 111, 112)
- DTE type validation
- Emission date validation (format YYYY-MM-DD, range 2003-04-01 to 2050-12-31)
- Automatic idempotency key generation for safe retries
- Organization management (current organization, authorized documents)
- Document querying by token
- Comprehensive error handling with custom error classes (`DocumentError`, `ApiError`, `AuthenticationError`, etc.)
- Error code mapping (OF-01 through OF-23) with descriptions
- Response handling with `DocumentResponse` class
- Base64 decoding utilities for PDF, XML, stamp, and logo
- Rails integration with Railtie and generator
- Configuration management with environment support (sandbox/production)
- Complete test suite with RSpec (130 examples, 100% passing)
- WebMock integration for API mocking in tests
- English attribute names with automatic mapping to API format
- Support for custom fields, IVA exceptional types, and email sending
- Sandbox companies helper for development and testing

### Technical Details
- Ruby 3.1+ required
- Uses Zeitwerk for automatic code loading
- Uses HTTParty for HTTP requests
- Uses dry-configurable for configuration management
- Comprehensive error handling with detailed error information
- Full test coverage with unit tests for all classes
