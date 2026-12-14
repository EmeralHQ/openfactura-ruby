# Open Factura Ruby SDK

A Ruby gem providing a DSL interface for interacting with the Open Factura API, supporting electronic document (DTE) emission and organization management.

## Installation

### From Private GitHub Repository (Recommended)

If you're installing from a private GitHub repository, add this to your `Gemfile`:

```ruby
# Option 1: Using SSH (requires SSH key setup)
gem 'openfactura', git: 'git@github.com:EmeralHQ/openfactura-ruby.git', branch: 'main'

# Option 2: Using HTTPS with Personal Access Token
# First, create a Personal Access Token (PAT) with 'repo' scope in GitHub
# Then add to your .env or credentials:
# GITHUB_TOKEN=your_personal_access_token
gem 'openfactura', git: 'https://#{ENV["GITHUB_TOKEN"]}@github.com/EmeralHQ/openfactura-ruby.git', branch: 'main'

# Option 3: Using HTTPS with credentials in Gemfile (less secure)
# gem 'openfactura', git: 'https://username:token@github.com/EmeralHQ/openfactura-ruby.git', branch: 'main'
```

**For Rails applications**, you may need to configure Bundler to use credentials:

1. Create or edit `~/.netrc` (Linux/Mac) or `%HOME%\_netrc` (Windows):
   ```
   machine github.com
   login your_username
   password your_personal_access_token
   ```

2. Or use SSH keys (recommended):
   ```bash
   # Generate SSH key if you don't have one
   ssh-keygen -t ed25519 -C "your_email@example.com"

   # Add to GitHub: Settings > SSH and GPG keys > New SSH key
   # Then use the git@github.com URL in your Gemfile
   ```

After adding to your Gemfile:

```bash
bundle install
```

### From RubyGems (Public Release)

If the gem is published to RubyGems:

```ruby
gem 'openfactura'
```

Then execute:

```bash
bundle install
```

### Or install directly

```bash
gem install openfactura
```

## Quick Start

### Rails Integration

For Rails applications, use the generator to create the initializer:

```bash
rails generate openfactura:install
```

This creates `config/initializers/openfactura.rb` with the configuration template.

### Configuration

Edit `config/initializers/openfactura.rb` (or configure manually):

```ruby
Openfactura.configure do |config|
  # Required: Your Open Factura API key
  config.api_key = ENV.fetch("OPENFACTURA_API_KEY", "your-api-key-here")

  # Environment: :sandbox or :production (default: :sandbox)
  config.environment = Rails.env.production? ? :production : :sandbox

  # Optional: Request timeout in seconds (default: 30)
  # config.timeout = 30

  # Optional: Retries after a 429 or 5xx (default: 2; 0 disables them)
  # config.max_retries = 2

  # Optional: Check that Totales add up before emitting (default: false, the SII does not)
  # config.validate_totals = true

  # Optional: Custom logger (default: nil, uses Rails.logger if available)
  # config.logger = Rails.logger

  # Optional: Override base URL (default: nil, uses environment-based URL)
  # config.api_base_url = nil
end
```

**Important:** Set your API key in environment variables:

```bash
# .env or .env.production
OPENFACTURA_API_KEY=your-api-key-here
```

## Usage

### Emitting DTE (Electronic Tax Documents)

The gem uses object-oriented classes to build DTE structures:

#### Basic Example

```ruby
# Build receiver
receiver = Openfactura::DSL::Receiver.new(
  rut: "76430498-5",
  business_name: "HOSTY SPA",
  business_activity: "SERVICIOS DE INFORMATICA",
  contact: "Contacto HOSTY",
  address: "ARTURO PRAT 527",
  commune: "Curicó"
)

# Build items
item = Openfactura::DSL::DteItem.new(
  line_number: 1,
  name: "Producto",
  quantity: 1,
  price: 2000,
  amount: 2000
)

# Build totals
totals = Openfactura::DSL::Totals.new(
  total_amount: 2380,
  tax_rate: "19"
)

# Build DTE
dte = Openfactura::DSL::Dte.new(
  type: 33,  # Invoice
  receiver: receiver,
  items: [item],
  totals: totals
)

# Get issuer from current organization
issuer = Openfactura.organizations.current_as_issuer

# Emit the document
response = Openfactura.documents.emit(
  dte: dte,
  issuer: issuer,
  response: ["PDF", "XML", "FOLIO", "TOKEN"]
)

# Access response
puts "Token: #{response.token}"
puts "Folio: #{response.folio}"
puts "Idempotency Key: #{response.idempotency_key}"
```

#### Using Hashes (Auto-conversion)

You can also pass hashes, and they'll be automatically converted to objects:

```ruby
dte = Openfactura::DSL::Dte.new(
  type: 33,
  receiver: {
    rut: "76430498-5",
    business_name: "HOSTY SPA",
    business_activity: "SERVICIOS DE INFORMATICA",
    contact: "Contacto HOSTY",
    address: "ARTURO PRAT 527",
    commune: "Curicó"
  },
  items: [
    {
      line_number: 1,
      name: "Producto",
      quantity: 1,
      price: 2000,
      amount: 2000
    }
  ],
  totals: {
    total_amount: 2380,
    tax_rate: "19"
  }
)

issuer = Openfactura.organizations.current_as_issuer
response = Openfactura.documents.emit(dte: dte, issuer: issuer)
```

#### Advanced Options

```ruby
response = Openfactura.documents.emit(
  dte: dte,
  issuer: issuer,
  response: ["PDF", "XML", "FOLIO", "TOKEN"],
  custom: {
    informationNote: "Nota informativa",
    paymentNote: "Pago a 30 días"
  },
  iva_exceptional: ["ARTESANO"],
  send_email: {
    to: "cliente@example.com",
    subject: "Su factura electrónica",
    body: "Adjunto encontrará su factura"
  },
  idempotency_key: "custom-key-12345"  # Optional, auto-generated if not provided
)
```

### DTE Classes

#### Dte

Main DTE class with validation:

```ruby
dte = Openfactura::DSL::Dte.new(
  type: 33,                    # Required: Valid DTE type (33, 34, 43, 46, 52, 56, 61, 110, 111, 112)
  folio: 0,                    # Optional: Defaults to 0 (auto-assigned)
  emission_date: "2024-01-15", # Optional: Defaults to today, format YYYY-MM-DD, range 2003-04-01 to 2050-12-31
  receiver: receiver,           # Required: Receiver object or hash
  items: [item1, item2],       # Required: Array of DteItem objects or hashes
  totals: totals,               # Required: Totals object or hash
  issuer: issuer,               # Optional: Issuer object or hash
  purchase_transaction_type: "1",  # Optional
  sale_transaction_type: "2",      # Optional
  payment_form: "3",               # Optional
  references: [reference]          # Optional, required for notes 56/61/111/112: Reference objects or hashes
)
```

#### Reference

Credit and debit notes (56, 61, 111, 112) must reference the document they modify; the API rejects
them otherwise. Any other document can also carry references, such as a purchase order (`801`).

```ruby
credit_note = Openfactura::DSL::Dte.new(
  type: 61,
  receiver: receiver,
  items: [item],
  totals: totals,
  references: [
    Openfactura::DSL::Reference.new(
      line_number: 1,                 # Required (NroLinRef)
      document_type: 33,              # Required (TpoDocRef): SII code of the referenced document
      folio: 211356,                  # Required (FolioRef)
      date: "2026-12-11",             # Required (FchRef): String YYYY-MM-DD or Date
      code: Openfactura::DSL::Reference::CORRECT_AMOUNTS, # CodRef, required in notes (see below)
      reason: "Corrige precio"        # Optional (RazonRef), truncated to 90 characters
    )
  ]
)
```

`code` says what the note does to the referenced document:

| Constant | CodRef | Meaning |
|---|---|---|
| `Reference::VOID` | 1 | Voids the referenced document |
| `Reference::CORRECT_TEXT` | 2 | Corrects text only; the item amounts must be 0 |
| `Reference::CORRECT_AMOUNTS` | 3 | Corrects amounts |

A note without references, or with a reference without `code`, raises
`Openfactura::ValidationError` before the request is sent.

#### Receiver

```ruby
receiver = Openfactura::DSL::Receiver.new(
  rut: "76430498-5",              # Required
  business_name: "HOSTY SPA",    # Required (automatically truncated to 100 characters)
  business_activity: "ACTIVIDADES DE CONSULTORIA",  # Required (automatically truncated to 40 characters)
  contact: "Juan Pérez",          # Optional (Contacto): omitted when blank, truncated to 80 characters
  address: "ARTURO PRAT 527",      # Required
  commune: "Curicó"               # Required
)
```

**Note:** The `business_name` field is automatically truncated to 100 characters and `business_activity` is automatically truncated to 40 characters when converting to API format. The gem handles this truncation automatically, so you can provide longer values if needed.

**RUT validation.** The `rut` of a `Receiver` and of an `Issuer` is checked when the document is
built, following the SII format: the body, a hyphen and the check digit, without dots
(`76430498-5`); a body between 100.000 and 99.000.000; and a check digit (`0`-`9` or `K`, either
case) that matches the body by modulo 11. Any other value raises `Openfactura::ValidationError`
before the request is sent:

```ruby
Openfactura::DSL::Receiver.new(rut: "11111111-2", ...).to_api_hash
# => Openfactura::ValidationError: Receiver validation failed: rut (RUTRecep) has an invalid check digit (expected 1, got 2)
```

`55555555-5`, the RUT the SII uses for foreign receivers without one (exports, Factura Turista),
is valid.

#### DteItem

```ruby
item = Openfactura::DSL::DteItem.new(
  line_number: 1,           # Required
  name: "Producto",           # Required
  quantity: 1,                # Required, up to 6 decimals and 14 significant digits
  price: 2000,                # Required, up to 6 decimals and 14 significant digits
  amount: 2000,               # Required, a whole number
  description: "Descripción", # Optional
  exempt: false               # Optional: true for exempt items
)
```

#### Totals

```ruby
totals = Openfactura::DSL::Totals.new(
  total_amount: 2380,        # Required (MntTotal) — the only field required for every DTE type
  net_amount: 2000,          # Optional (MntNeto)
  tax_amount: 380,           # Optional (IVA)
  exempt_amount: 0,          # Optional (MntExe)
  tax_rate: "19",            # Optional (TasaIVA), a percentage: 19, not 0.19
  period_amount: 2380,       # Optional (MontoPeriodo)
  amount_to_pay: 2380        # Optional (VlrPagar)
)
```

`total_amount` is the only field the SII requires across all document types, so it is the
only one this gem enforces. The remaining fields are *conditional*: which ones you must send
— and which ones you must **not** send — depends on the DTE type:

| DTE type | Totals |
|---|---|
| Affected invoice (33), debit/credit note (56/61), dispatch note (52) | `net_amount`, `tax_rate`, `tax_amount`, `total_amount` |
| Exempt invoice (34) | `exempt_amount` and `total_amount`, **without** `net_amount`/`tax_amount` |
| Export (110/111/112) | `total_amount` (+ `exempt_amount`), **without** `net_amount`/`tax_amount`/`tax_rate` |

Sending a field that does not apply to the type is rejected by the API with an `OF-10`
error. The gem does not currently validate this per type — see the SII document format for
the full conditionality matrix.

#### Amounts are sent as given, or rejected

The gem never rounds or truncates an amount. A value it cannot send exactly as you gave it raises
`Openfactura::ValidationError` when the document is built, naming the field and the value. The SII
accepts wrong amounts, so the only fix after emitting is a credit or debit note.

A value is a number (`Integer`, `Float`, `BigDecimal`…) or a numeric String such as `"119000"`,
`"48297.9"` or `"-500"`, and each field admits these:

| Fields | Must be |
|---|---|
| `DteItem#amount` and, in `Totals`, `total_amount`, `net_amount`, `tax_amount`, `exempt_amount`, `period_amount` and `amount_to_pay` | A whole number: `1190`, `1190.0` or `"1190"`, not `1190.5` |
| `DteItem#quantity` and `DteItem#price` | A number with up to 6 decimals and 14 significant digits, the most the API keeps |
| `Totals#tax_rate` | A percentage from 1 to 100 with up to 2 decimals: `19`, not `0.19` |

```ruby
Openfactura::DSL::DteItem.new(line_number: 1, name: "x", quantity: 1, price: 100, amount: "abc").to_api_hash
# => Openfactura::ValidationError: DteItem validation failed: amount (MontoItem) is not numeric: "abc"

Openfactura::DSL::Totals.new(total_amount: 1190.5).to_api_hash
# => Openfactura::ValidationError: Totals validation failed: total_amount (MntTotal) must be a whole number: 1190.5

Openfactura::DSL::DteItem.new(line_number: 1, name: "x", quantity: 1.2345678, price: 100, amount: 123).to_api_hash
# => Openfactura::ValidationError: DteItem validation failed: quantity (QtyItem) has more than 6 decimals: 1.2345678

Openfactura::DSL::Totals.new(total_amount: 1190, tax_rate: 0.19).to_api_hash
# => Openfactura::ValidationError: Totals validation failed: tax_rate (TasaIVA) must be a percentage
#    from 1 to 100 with up to 2 decimals, such as 19 and not 0.19: 0.19
```

**Round before you build the document.** `Float` arithmetic leaves decimals you did not write:
`0.57 * 100` is `56.99999999999999` and `0.1 + 0.2` is `0.30000000000000004`, and both are
rejected. Use `.round` for an amount in pesos and `.round(6)` for a quantity or a price. How to
round is your decision; for amounts in pesos the law drops fractions under 50 centavos and takes 50
or more up (Ley 18.267 art. 21), which is what `Float#round` does.

These rules follow what the API does, checked on the sandbox on 2026-12-13 with type 33:

- **Six decimals.** The API emits `QtyItem: 1.234567` and `PrcItem: 1000.123456` intact, and
  answers `OF-08` to a seventh decimal.
- **Fourteen significant digits.** The API accepts a quantity or price with more and rounds the
  rest off in the DTE itself: `123456789.123456` is emitted as `123456789.12346`. The gem rejects
  it instead.
- **Whole amounts.** The API answers `OF-08` to `MntTotal: 2380.5`. This gem applies the rule to
  every DTE type, exports (110, 111, 112) included, so an export amount with decimals in a foreign
  currency cannot be emitted with it.
- **`tax_rate`.** The gem checks the format only. A rate below 1 is rejected even though the SII
  format admits it, because it is all but certainly the fraction (`0.19`) passed for the
  percentage (`19`). Which rate is in force is the API's call: today it answers `OF-10` ("Tasa
  errónea") to any rate other than `19`, `19.5` included.

Two things the gem leaves to the API:

- A quantity or price under `0.0001` is answered with `OF-08` ("No es un valor válido"), although
  it has six decimals or fewer.
- The API checks each line: it answers `OF-10` when `amount` is more than one peso away from
  `quantity` × `price`.

`0` is a valid amount.

#### Checking that totals add up (opt-in)

The SII does not reject a DTE whose arithmetic is wrong. Its document format says so (rule 8 of the
amount rules): it rejects missing or malformed fields, and content errors such as a miscalculated
IVA are corrected afterwards with a credit or debit note.

The API does check the arithmetic and answers `OF-10`, but with a tolerance. On the sandbox
(2026-12-13, type 33) it emitted an IVA one peso off and a total up to three pesos off, and
rejected an IVA two pesos off. Within that margin a document that does not add up is emitted as is.

With `validate_totals: true`, `documents.emit` checks the totals before sending anything and raises
`Openfactura::ValidationError` if they do not add up:

```ruby
client = Openfactura::Client.new(api_key: key, validate_totals: true)
# or, for the default client: Openfactura.configure { |config| config.validate_totals = true }

totals = Openfactura::DSL::Totals.new(net_amount: 100_000, tax_amount: 19_000, total_amount: 200_000, tax_rate: 19)
client.documents.emit(dte: Openfactura::DSL::Dte.new(type: 33, totals: totals, ...), issuer: issuer)
# => Openfactura::ValidationError: Totals validation failed: total_amount (MntTotal) = 200000 does
#    not match net_amount + tax_amount + exempt_amount (MntNeto + IVA + MntExe) = 119000
```

What it checks:

- `total_amount` = `net_amount` + `tax_amount` + `exempt_amount`. A missing one counts as 0; with
  none of the three there is nothing to check.
- `tax_amount` = `net_amount` × `tax_rate` / 100 rounded to the peso, when the three are present.
  Fractions under 50 centavos are dropped and 50 or more go up: a net amount of 150 at 19% is an
  IVA of 29, not 28. That is the rule of Ley 18.267 art. 21, which the SII applies to the IVA of
  an invoice in [Oficio 3.257 of 2009](https://www.sii.cl/pagina/jurisprudencia/adminis/2009/ventas/ja3257.htm).

That `tax_rate` is a percentage is checked always, with or without this option (see
[Amounts are sent as given, or rejected](#amounts-are-sent-as-given-or-rejected)).

The IVA has to match to the peso, because the rule gives a single whole number. That is stricter
than the API, which lets a difference of one peso through. If you work back from a price with IVA included, compute the IVA
from the rounded net amount rather than as `gross - net`, which can be one peso off: a gross
price of 680 is a net amount of 571 and an IVA of 108, for a total of 679.

It is **off by default** because it is stricter than the SII and the API, and it only runs on the types where
that sum is the whole formula for what this gem can send: **33, 34, 52, 56 and 61**. It skips the
settlement invoice (43), whose total subtracts commissions and admits negative amounts; the purchase
invoice (46), whose total subtracts the IVA withheld; and exports (110, 111, 112), which are in a
foreign currency and can have a total of 0. It does not compare the totals with the detail lines.

#### Issuer

```ruby
issuer = Openfactura::DSL::Issuer.new(
  rut: "76795561-8",                    # Required
  business_name: "HAULMER CHILE SPA",   # Required (automatically truncated to 100 characters)
  business_activity: "VENTA AL POR MENOR",  # Required (automatically truncated to 80 characters)
  economic_activity_code: "479100",     # Required
  address: "ARTURO PRAT 527",           # Required
  commune: "Curicó",                    # Required
  sii_branch_code: "81303347",          # Optional
  phone: "+56912345678"                 # Optional
)
```

**Note:** The `business_name` field is automatically truncated to 100 characters and `business_activity` is automatically truncated to 80 characters when converting to API format. The gem handles this truncation automatically, so you can provide longer values if needed.

### Working with Organizations

```ruby
# Get current organization (based on API key)
org = Openfactura.organizations.current

# Access organization attributes
puts "RUT: #{org.rut}"
puts "Razón Social: #{org.razon_social}"
puts "Dirección: #{org.direccion}"
puts "Comuna: #{org.comuna}"
puts "Email: #{org.email}"

# Get primary economic activity
primary_activity = org.primary_activity
puts "Giro: #{primary_activity[:giro]}"
puts "Código: #{primary_activity[:codigoActividadEconomica]}"

# Convert to issuer object (recommended)
issuer = Openfactura.organizations.current_as_issuer
# Returns an Issuer object ready to use in DTE emission

# Get organization with extra fields (e.g., logo)
org_with_logo = Openfactura.organizations.current(extra_fields: "logo")

# Get organization authorized documents with available folios
documents_info = Openfactura.organizations.documents
# Returns the API's JSON as is, with String keys:
# { "rut" => "...", "documentos" => [{ "dte" => "33", "disponible" => 100, "vencimiento" => "..." }, ...] }
```

### Querying Emitted Documents

The `find_by_token` method returns a `DocumentQueryResponse` object that adapts to different query types:

```ruby
# Query document JSON data (default)
response = Openfactura.documents.find_by_token(token: "token-del-documento", value: "json")
# Access document data, read from the DTE header (Encabezado) the API returns
puts response.folio                 # 4321 (Integer)
puts response.document.type         # 33
puts response.document.issuer_rut   # RUTEmisor
puts response.document.receiver_rut # RUTRecep
puts response.document.amount       # MntTotal
puts response.document.tax_amount   # IVA
puts response.document.created_at   # FchEmis, "YYYY-MM-DD"
# Or use the content helper
document = response.content  # Returns Document object

# Query document status
response = Openfactura.documents.find_by_token(token: "token-del-documento", value: "status")
puts response.status  # "Aceptado", "Pendiente", "Rechazado", or "Aceptado con Reparo"
puts response.document.status  # Also available via document object

# Query PDF content (base64)
response = Openfactura.documents.find_by_token(token: "token-del-documento", value: "pdf")
pdf_base64 = response.pdf  # Base64 encoded PDF string
pdf_binary = response.decode_pdf  # Decoded PDF binary data
puts response.folio  # Folio number if available

# Query XML content (base64)
response = Openfactura.documents.find_by_token(token: "token-del-documento", value: "xml")
xml_base64 = response.xml  # Base64 encoded XML string
xml_string = response.decode_xml  # Decoded XML string (handles ISO-8859-1 encoding)
puts response.folio  # Folio number if available

# Query Cedible content (base64)
response = Openfactura.documents.find_by_token(token: "token-del-documento", value: "cedible")
cedible_base64 = response.cedible  # Base64 encoded Cedible string
cedible_binary = response.decode_cedible  # Decoded Cedible binary data
puts response.folio  # Folio number if available

# Common properties available on all responses
puts response.token  # Document token
puts response.query_type  # "json", "status", "pdf", "xml", or "cedible"
puts response.document?  # true for "json" and "status" queries
puts response.to_h  # Convert to hash
```

#### DocumentQueryResponse Methods

| Method | Return Type | Description |
|--------|-------------|-------------|
| `token` | String | Document token |
| `query_type` | String | Query type: "json", "status", "pdf", "xml", "cedible" |
| `document` | Document | Document object (for "json" and "status" queries) |
| `status` | String | Status string (for "status" query) |
| `pdf` | String | Base64 PDF content (for "pdf" query) |
| `xml` | String | Base64 XML content (for "xml" query) |
| `cedible` | String | Base64 Cedible content (for "cedible" query) |
| `folio` | Integer | Folio number (when available) |
| `content` | Mixed | Returns content based on query type |
| `document?` | Boolean | True if document object is available |
| `decode_pdf` | String | Decoded PDF binary data |
| `decode_xml` | String | Decoded XML string (ISO-8859-1 → UTF-8) |
| `decode_cedible` | String | Decoded Cedible binary data |
| `to_h` | Hash | Convert response to hash |

### Response Handling

The `emit` method returns a `DocumentResponse` object:

```ruby
response = Openfactura.documents.emit(dte: dte, issuer: issuer, response: ["PDF", "XML", "FOLIO", "TOKEN"])

# Available attributes
response.token           # String: Document tracking token
response.folio           # Integer: Assigned folio number
response.resolution      # Hash: Resolution date and number
response.pdf             # String: PDF in base64 (if requested)
response.xml             # String: XML in base64 (if requested)
response.stamp           # String: Stamp image in base64 (if requested)
response.logo             # String: Logo image in base64 (if requested)
response.warning         # String: Warnings (if any)
response.idempotency_key # String: Idempotency key used (generated or provided)

# Helper methods
response.success?        # Boolean: Check if emission was successful
response.decode_pdf      # Decode base64 PDF to binary
response.decode_xml      # Decode base64 XML (handles ISO-8859-1 encoding)
response.decode_stamp    # Decode base64 stamp image
response.decode_timbre    # Alias for decode_stamp (backward compatibility)
response.decode_logo     # Decode base64 logo image
response.to_h            # Convert to hash
```

## Error Handling

The gem provides comprehensive error handling with custom error classes:

```ruby
begin
  response = Openfactura.documents.emit(dte: dte, issuer: issuer)
rescue Openfactura::DocumentError => e
  # Document emission errors (OF-01, OF-02, etc.)
  puts "Error: #{e.message}"
  puts "Code: #{e.code}"
  puts "Description: #{e.error_description}"

  # Check if error has field-specific details
  if e.details?
    puts "Fields with errors: #{e.error_fields.join(', ')}"

    # Get details for a specific field
    field_errors = e.details_for_field("Encabezado.Emisor.RUTEmisor")
    field_errors.each do |detail|
      puts "  #{detail[:field]}: #{detail[:issue]}"
    end
  end

  # Get error description for any code
  desc = Openfactura::DocumentError.error_description("OF-01")
rescue Openfactura::AuthenticationError => e
  # Authentication failures (401)
  puts "Authentication failed"
rescue Openfactura::ValidationError => e
  # Configuration validation errors
  puts "Configuration error: #{e.message}"
rescue Openfactura::NotFoundError => e
  # Resource not found (404)
  puts "Resource not found"
rescue Openfactura::RateLimitError => e
  # Rate limit exceeded (429)
  puts "Rate limit exceeded"
rescue Openfactura::ApiError => e
  # Other API errors
  puts "API Error: #{e.message}"
  puts "Status: #{e.status_code}" if e.respond_to?(:status_code)
  puts "Response: #{e.response_body}" if e.respond_to?(:response_body)
end
```

### Recovering a DTE After a Retry (OF-06)

`emit` always sends an `Idempotency-Key` (generated if you don't pass one), and the API remembers it
for **24 hours**. If an emission times out, the document may have been emitted anyway. Retry with the
**same** key: the API answers `OF-06` instead of emitting again, and the error carries the token of
the document it already emitted. Use it to fetch that document:

```ruby
key = invoice.idempotency_key # store it before calling emit, so a retry can reuse it

begin
  response = Openfactura.documents.emit(dte: dte, issuer: issuer, idempotency_key: key)
  invoice.update!(token: response.token, folio: response.folio)
rescue Openfactura::DocumentError => e
  raise unless e.base_code == "OF-06" && e.token

  # Already emitted: recover it instead of emitting a second one
  emitted = Openfactura.documents.find_by_token(token: e.token, value: "json")
  invoice.update!(token: e.token, folio: emitted.folio)
end
```

Retry within the 24 hours. After that the key expires and the same request emits a **second** DTE.

### Error Codes

The gem includes a complete mapping of Open Factura error codes:

- **OF-01**: Faltan datos obligatorios
- **OF-02**: Faltan campos obligatorios en el dte
- **OF-03**: Validación de Permisos
- **OF-04**: Validación de Firma electrónica
- **OF-05**: Tipo Dte no soportado
- **OF-06**: Validación Idempotencia
- **OF-07**: Validación de Folios
- **OF-08**: Validación de Esquema
- **OF-09**: Validación de Relaciones
- **OF-10**: Validación de Campos
- **OF-11**: Validación de PDF
- **OF-12**: Generación XML
- **OF-13**: Error en DB
- **OF-20**: Datos de entrada incorrectos
- **OF-21**: Base de datos no disponible intente más tarde
- **OF-22**: Problema al procesar los datos
- **OF-23**: DTE no soportado (bloqueo temporal)

The API also returns sub-codes that the docs do not list, such as `OF-10.1` for a missing
`Referencia`. `e.code` keeps the sub-code as the API sent it, `e.base_code` drops it, and
`error_description` describes it by its base code (`OF-10.1` → "Validación de Campos"). Branch on
`base_code`, so a sub-code does not fall through:

```ruby
rescue Openfactura::DocumentError => e
  case e.base_code
  when "OF-10" then show_field_errors(e.details) # OF-10 and OF-10.1
  when "OF-06" then recover(e.token)
  else raise
  end
end
```

## Complete Example: Rails Controller

```ruby
class InvoicesController < ApplicationController
  def create
    # Build DTE from params
    dte = build_dte_from_params

    # Get issuer from current organization
    issuer = Openfactura.organizations.current_as_issuer

    # Emit document
    response = Openfactura.documents.emit(
      dte: dte,
      issuer: issuer,
      response: ["PDF", "FOLIO", "TOKEN"]
    )

    # Save to database
    invoice = Invoice.create!(
      token: response.token,
      folio: response.folio,
      pdf_base64: response.pdf,
      idempotency_key: response.idempotency_key,
      total_amount: params[:total_amount]
    )

    render json: { invoice: invoice, token: response.token }
  rescue Openfactura::DocumentError => e
    render json: {
      error: e.message,
      code: e.code,
      description: e.error_description,
      details: e.details
    }, status: :unprocessable_entity
  end

  private

  def build_dte_from_params
    Openfactura::DSL::Dte.new(
      type: 33,
      receiver: Openfactura::DSL::Receiver.new(
        rut: params[:receiver_rut],
        business_name: params[:receiver_name],
        business_activity: params[:receiver_business_activity],
        contact: params[:receiver_contact],
        address: params[:receiver_address],
        commune: params[:receiver_commune]
      ),
      items: build_items_from_params,
      totals: build_totals_from_params
    )
  end

  def build_items_from_params
    params[:items].map.with_index(1) do |item, index|
      Openfactura::DSL::DteItem.new(
        line_number: index,
        name: item[:name],
        quantity: item[:quantity],
        price: item[:price],
        amount: item[:amount]
      )
    end
  end

  def build_totals_from_params
    Openfactura::DSL::Totals.new(
      total_amount: params[:total_amount],
      tax_rate: "19"
    )
  end
end
```

## Configuration Options

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `api_key` | String | `nil` | **Required.** Your Open Factura API key |
| `environment` | Symbol | `:sandbox` | Environment: `:sandbox` or `:production` |
| `timeout` | Integer or Float | `30` | Request timeout in seconds; must be positive |
| `logger` | Object | `nil` | Custom logger (uses Rails.logger if available) |
| `api_base_url` | String | `nil` | Override base URL (uses environment-based URL if nil) |
| `max_retries` | Integer | `2` | Retries after a 429 or 5xx; `0` disables them (see below) |
| `validate_totals` | Boolean | `false` | Check that the totals add up before emitting (see [Checking that totals add up](#checking-that-totals-add-up-opt-in)) |

Changing a setting rebuilds the default client, so a later `Openfactura.configure` or a single
assignment such as `Openfactura.config.timeout = 60` takes effect on the next call. Clients built
with `Openfactura::Client.new` never read `Config` and are not affected.

### Retries

The API allows **3 requests per second and 100 per minute** and answers `429` above that. The client
retries a `429` or a `5xx` up to `max_retries` times (2 by default) before raising
`Openfactura::RateLimitError` or `Openfactura::ServerError`:

- On a `429` it waits the seconds the API asks for (`"Try again in X seconds"`). When the message
  doesn't say, and on a `5xx`, it backs off exponentially: about 0.5 s, then 1 s, plus random jitter.
- A `GET` is always retried. A `POST` is retried only when it sends an `Idempotency-Key`, which
  `documents.emit` always does. If the first attempt did emit before failing, the retry gets `OF-06`
  instead of a second DTE: see [Recovering a DTE After a Retry](#recovering-a-dte-after-a-retry-of-06).
- Other errors (`400`, `401`, `404`, timeouts, connection failures) are not retried.

A retry blocks the calling thread while it waits. In a background job that has its own retry, set
`max_retries: 0` to avoid stacking both.

### Multi-tenant applications

`Openfactura.configure` sets up a single default client, which is what most applications need. If
your application emits documents on behalf of several contributors, build a client per tenant
instead — each one holds its own credentials and shares nothing with the others, so it is safe to
use them concurrently:

```ruby
client = Openfactura::Client.new(
  api_key:     tenant.openfactura_api_key,
  environment: Rails.env.production? ? :production : :sandbox,
  timeout:     30,           # optional
  logger:      Rails.logger, # optional
  max_retries: 2,            # optional
  validate_totals: true      # optional
)

client.documents.emit(dte: dte, issuer: issuer)
client.documents.find_by_token(token: token, value: "pdf")
client.organizations.current
```

Every client exposes the same DSL as the `Openfactura.*` facade — `documents` and `organizations`.
A client is frozen once built: to change credentials or environment, build a new one.

### Environment URLs

- **Sandbox**: `https://dev-api.haulmer.com`
- **Production**: `https://api.haulmer.com`

## Sandbox Companies

For development and testing, Open Factura provides two sandbox companies:

### Haulmer SPA
- **API Key**: `928e15a2d14d4a6292345f04960f4bd3`
- **RUT**: `76795561-8`
- **Razón Social**: `HAULMER CHILE SPA`

### Hosty SPA
- **API Key**: `41eb78998d444dbaa4922c410ef14057`
- **RUT**: `76430498-5`
- **Razón Social**: `HOSTY SPA`

To point the gem at the sandbox, configure one of these keys with `environment: :sandbox`:

```ruby
Openfactura.configure do |config|
  config.api_key = ENV.fetch("OPENFACTURA_API_KEY") # e.g. the Haulmer demo key above
  config.environment = :sandbox
end
```

These are the demo keys Open Factura publishes in its own documentation, not secrets. The gem does
not ship them: `Openfactura::SandboxCompanies` now lives with the integration specs, in
`spec/fixtures/`.

## Valid DTE Types

The gem supports the following DTE types:

- **33**: Factura Electrónica
- **34**: Factura No Afecta o Exenta Electrónica
- **43**: Liquidación-Factura Electrónica
- **46**: Factura de Compra Electrónica
- **52**: Guía de Despacho Electrónica
- **56**: Nota de Débito Electrónica
- **61**: Nota de Crédito Electrónica
- **110**: Factura de Exportación
- **111**: Nota de Débito de Exportación
- **112**: Nota de Crédito de Exportación

Notes (56, 61, 111, 112) require `references` (see [Reference](#reference)).

## English-Spanish Glossary

This glossary maps Open Factura API terms (in Spanish) to the English class and method names used in this gem:

### Core Terms

| Spanish (API) | English (Gem) | Description |
|--------------|---------------|-------------|
| **Documento Tributario Electrónico (DTE)** | `Dte` | Electronic Tax Document |
| **Emisor** | `Issuer` | The company/person issuing the document |
| **Receptor** | `Receiver` | The company/person receiving the document |
| **Folio** | `folio` | Sequential number assigned to a document |
| **Timbre** | `stamp` | Digital stamp/seal on electronic documents |
| **RUT** | `rut` | Tax ID number (Rol Único Tributario), as `body-check digit` without dots, e.g. `76795561-8`. Validated by the gem (see Receiver) |
| **SII** | `SII` | Chilean Tax Service (Servicio de Impuestos Internos) |
| **Organización** | `Organization` | Company/organization data |

### Resource Classes

| Spanish Concept | English Class | Location |
|----------------|---------------|----------|
| Documento | `Openfactura::Document` | `lib/openfactura/resources/document.rb` |
| Respuesta de Emisión | `Openfactura::DocumentResponse` | `lib/openfactura/resources/document_response.rb` |
| Respuesta de Consulta | `Openfactura::DocumentQueryResponse` | `lib/openfactura/resources/document_query_response.rb` |
| Error de Documento | `Openfactura::DocumentError` | `lib/openfactura/resources/document_error.rb` |
| Organización | `Openfactura::Organization` | `lib/openfactura/resources/organization.rb` |

### DSL Classes

| Spanish Concept | English Class | Location |
|----------------|---------------|----------|
| DTE | `Openfactura::DSL::Dte` | `lib/openfactura/dsl/dte.rb` |
| Receptor | `Openfactura::DSL::Receiver` | `lib/openfactura/dsl/receiver.rb` |
| Item de DTE | `Openfactura::DSL::DteItem` | `lib/openfactura/dsl/dte_item.rb` |
| Totales | `Openfactura::DSL::Totals` | `lib/openfactura/dsl/totals.rb` |
| Emisor | `Openfactura::DSL::Issuer` | `lib/openfactura/dsl/issuer.rb` |
| Referencia | `Openfactura::DSL::Reference` | `lib/openfactura/dsl/reference.rb` |

### DSL Modules

| Spanish Concept | English DSL | Location |
|----------------|-------------|----------|
| Documentos | `Openfactura.documents` | `lib/openfactura/dsl/documents.rb` |
| Organizaciones | `Openfactura.organizations` | `lib/openfactura/dsl/organizations.rb` |

## Development

After checking out the repo, run `bin/setup` to install dependencies. Then, run `bundle exec rspec` to run the tests.

To install this gem onto your local machine, run `bundle exec rake install`.

## Contributing

Bug reports and pull requests are welcome on GitHub at https://github.com/calrrox/openfactura-ruby.

## License

The gem is available as open source under the terms of the [MIT License](LICENSE.txt).

## References

- [Open Factura API Documentation](https://docsapi-openfactura.haulmer.com/)
