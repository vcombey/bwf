# OpenAPI compatibility

Bwf imports local OpenAPI 3.0.x and 3.1.x documents. The generator follows local JSON Pointers, including escaped component names. It emits Bend types for referenced schemas used by requests and responses, validates incoming values, and generates encoders for outgoing values. API operation IDs, record labels and enum values may contain punctuation. The original property names and enum values are preserved on the wire.

## What the types express

| Contract | Bend representation and behavior |
| --- | --- |
| Required, nullable string | `Maybe<&2, String>`. The key must be present. |
| Optional, nullable string | `Maybe<&2, Maybe<&2, String>>`. Omission, explicit null and a string remain distinct. |
| Signed, 64-bit or unbounded integer | A nominal type containing a checked decimal string. Checking the sign, digits and bounds uses no floating point. A bounded unsigned 32-bit domain retains the existing U32 representation. |
| JSON number | A nominal type wrapping a checked JSON number lexeme, including signed fractions and exponents. |
| String formats such as uri, email and date-time | Strings. These format annotations do not validate the string contents. |
| An object of arbitrary keys | A list of key/value pairs. A schema in `additionalProperties` determines the value type. Without a value restriction, values retain their JSON representation. Decoders reject duplicate properties. |
| A record with named properties | Required fields and optional fields become Bend fields. With `additionalProperties: false`, decoding rejects unknown keys. Open records with declared fields project onto those fields. |
| Alternatives with distinct JSON kinds | Generated variants for supported `oneOf`, `anyOf` and type lists. A union of string and integer distinguishes `"42"` from `42`. A nullable pair uses `Maybe`. |
| String enums with repeated names across types | The generator disambiguates conflicting constructors inside the Bend module. Each encoder emits the original enum value. |

## Known boundaries

- HTTP mounting requires explicit supported responses and body media. Webhooks, callbacks, authentication schemes from OpenAPI, header/cookie parameters, general response headers, status ranges, default responses, multipart requests and content negotiation need more framework support. An explicit security requirement fails generation. Bwf session and CSRF policies remain available through the framework's existing access setting.
- The URL compiler handles scalar query values and whole-segment captures using Bend identifier names. Stripe uses nested URL-encoded objects, arrays and parameter serialization styles beyond this subset.
- Schema composition covers single-branch wrappers and JSON-kind-disjoint alternatives. Recursive types, external references, general intersections, object discriminators, overlapping variants, and mixed records with a typed catch-all currently fail generation. OpenAPI 3.0 nullable compositions without an explicit type also fail. In particular, several Stripe references use this spelling.
- Schema validation supports selected constraints. General regular expressions, array cardinality and uniqueness, numeric multiples, arbitrary decimal bounds, the full JSON Schema vocabulary and directional readOnly/writeOnly records are outside this subset. For an integer input, the decoder expects decimal integer spelling. JSON Schema also considers integral values written as `1.0` or `1e2` to be integers.
- Inventory entries record the first blocking diagnostic for each isolated case. An API may have several independent blockers. Sampling and seeded tests cannot establish compatibility with every OpenAPI document.

## Reproduce the corpus run

The inputs are upstream API descriptions pinned by Git commit. Only the initial downloads use the network. The probes never invoke a described endpoint.

```sh
mkdir -p build/openapi-corpus
curl -fsSL https://raw.githubusercontent.com/github/rest-api-description/d560905bbf50d79e40d6a006ce2e5834cfd86a31/descriptions-next/api.github.com/api.github.com.json -o build/openapi-corpus/github31.json
curl -fsSL https://raw.githubusercontent.com/stripe/openapi/a8f2a259ab96578fa3475562e91614d420283530/openapi/spec3.json -o build/openapi-corpus/stripe.json
shasum -a 256 build/openapi-corpus/github31.json build/openapi-corpus/stripe.json
python3 tests/openapi_corpus.py build/openapi-corpus/github31.json build/openapi-corpus/stripe.json --verify-bend --report build/openapi-corpus/verified.json --schema-issues build/openapi-corpus/schema-issues.json
for seed in 1729 27701 41083 65537; do
  python3 tests/openapi_fuzz.py --generate-only --seed "$seed" --schemas 2500 || exit 1
done
python3 tests/openapi_fuzz.py --seed 1729 --schemas 2500 --bend-schemas 20
```

| Input | SHA-256 |
| --- | --- |
| GitHub 3.1 | `815458acec192fa555b3d2ae66c7e413c165ce28819a551da831fffcd937b62f` |
| Stripe 3.0 | `7cff4cc46d0654101a36a3302f7544640f5f73e4f3cad6f264f0e23c19fa1776` |

The inventory checks the full document, then each operation with its inherited operation policies and component graph, then each component as both a request and a response. A separate wire-only operation probe removes the security requirement to reveal subsequent serialization blockers. Isolated operations omit document-level webhooks. Inventory counts measure Bend source generation. The nested audit evaluates each inline schema as an independent JSON codec and records failures by JSON Pointer. This reveals inner constraints behind a rejected endpoint. A constraint used inside a supported parent can have different support when considered alone. The optional Bend probes compile selected real components and check acceptance, rejection and JSON round trips. The seeded test builds fresh schemas, shuffles named URL parameters, and exercises generated codecs with concrete valid and invalid inputs. Its comparison distinguishes booleans from numbers and compares decimal values without conversion to binary floating point. The framework test suite runs a smaller seed by default.

### Results for the pinned inputs

| Input | Operations generating source, before → after | Components generating both codecs, before → after | First whole-document blocker |
| --- | --- | --- | --- |
| GitHub REST 3.1 | 0 → 584 of 1,281 | 10 → 667 of 995 | Webhooks |
| Stripe 3.0 | 0 → 0 of 612 | 0 → 1,142 of 1,538 | Required authentication |

For GitHub, 240 isolated operations first failed on response headers. For Stripe, the wire-only probe first rejected the form schema or encoding on 312 operations, parameter serialization for `expand` on 217 and for `created` on 49. Among Stripe components, 336 first failed on a nullable composition lacking an explicit type.

The independent nested audit visited 49,289 GitHub schema locations and recorded 2,952 diagnostics. It visited 28,880 Stripe locations and recorded 4,340 diagnostics. These figures count occurrences, including repeated schemas and references.
