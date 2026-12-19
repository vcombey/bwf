# OpenAPI compatibility

Bwf imports local OpenAPI 3.0.x, 3.1.x and 3.2.x documents. The generator follows local JSON Pointers, including escaped component names. It emits Bend types for referenced schemas used by requests and responses, validates incoming values, and generates encoders for outgoing values. API operation IDs, record labels and enum values may contain punctuation. The original property names and enum values are preserved on the wire.

## Session authentication

Declare the cookie once. The security scheme name is local to your document.

```yaml
components:
  securitySchemes:
    Session:
      type: apiKey
      in: cookie
      name: bwf_session
security: [{Session: []}]
```

With this root policy, every operation requires a signed-in user unless it overrides `security`. Without a root policy, operations allow anonymous access by default.

| Effective security | Action context | Journal example |
| --- | --- | --- |
| `[{Session: []}]` | `Controller.SignedIn` | `GET /editor` requires a user |
| `[{Session: []}, {}]` or the reverse | `Contract.Visitor` | `GET /` can personalize the feed |
| `[]` or `[{}]` | `Controller.Config` | `GET /healthz` skips the session store |
| `[]` or `[{}]` | `Controller.Context` | `GET /login` opens a session for CSRF |

In a project route, the context parameter of `action` follows the optional locale. Use `Controller.Context` for an anonymous session. URL-encoded forms require a session for CSRF, so `bwf sync` chooses this type for those forms even before an action exists. A cookie alone never proves that the session belongs to a user. BWF checks the session and its user ID before passing `Controller.SignedIn`.

With optional authentication, a bodyless POST, PUT, PATCH or DELETE can run anonymously without a cookie. If a client sends the session cookie, BWF requires an existing session and its `X-CSRF-Token`. Operations with request bodies currently require either public or mandatory authentication.

To migrate from `x-bwf-access`, replace `signed-in` and `visitor` with the first two policies above. For `public` and `session`, remove the extension and keep the context type. Override any global authentication requirement with `security: []`. The compiler rejects the old extension, mismatched action types, and unsupported requirements, including combinations with another scheme.

## HTML and HTMX

Declare `text/html` under the response status. If the operation also produces JSON, BWF negotiates the representation with `Accept` first. For HTML, direct visits, history restores and boosted GETs with no explicit target receive the layout. Other HTMX requests receive the action's HTML without the layout.

When migrating a controller, remove the HTMX flag from the operation and the rendering boolean from the action. Return the same HTML constructor for each status in both cases. If the browser needs just one element, use `hx-select` to extract it or give the element its own GET. [Journal's pagination](../examples/canonical/components/Feed.bend) uses a separate GET to skip the popular tags query while keeping the full page URL in browser history.

## HTTP QUERY

In OpenAPI 3.2 use the `query` field on a path. In 3.0 and 3.1 put the operation under `x-oai-additionalOperations.QUERY`. Both declarations generate the same typed HTTP handler. With `x-bwf-mcp: true`, its JSON body is also available as the tool’s `arguments.body`. The Journal example exposes `searchArticles` at `QUERY /articles`. Creation still uses `POST /articles`.

OpenAPI 3.2 also supports `additionalOperations` for custom HTTP methods. BWF preserves their case when routing. The schema and media-type limits below apply to all three versions. [OpenAPI 3.2 Path Item](https://spec.openapis.org/oas/v3.2.1.html#path-item-object) · [OpenAPI extension for earlier versions](https://spec.openapis.org/registry/extension/x-oai-additionalOperations)

## What the types express

| Contract | Bend representation and behavior |
| --- | --- |
| Required, nullable string | `Maybe<&2, String>`. The key must be present. |
| Optional, nullable string | `Maybe<&2, Maybe<&2, String>>`. Omission, explicit null and a string remain distinct. |
| Signed, 64-bit or unbounded integer | A nominal type containing a checked decimal string. Checking the sign, digits and bounds uses no floating point. A bounded unsigned 32-bit domain retains the existing U32 representation. |
| JSON number | A nominal type wrapping a checked JSON number lexeme, including signed fractions and exponents. |
| String formats such as uri, email and date-time | Annotations by default. Supported formats can opt into checked strings with `x-bwf-validate-format: true`. |
| An object of arbitrary keys | A list of key/value pairs. A schema in `additionalProperties` determines the value type. Without a value restriction, values retain their JSON representation. Decoders and generated map constructors reject duplicate properties. Use `make_Dictionary(rows)` for a map named Dictionary. |
| A record with named properties | Required fields and optional fields become Bend fields. With `additionalProperties: false`, decoding rejects unknown keys. Open records with unrestricted extra fields project onto the declared fields. A typed catch-all instead keeps the declared fields and checked extra pairs. |
| Alternatives with distinct JSON kinds | Generated variants for supported `oneOf`, `anyOf` and type lists. A union of string and integer distinguishes `"42"` from `42`. A nullable pair uses `Maybe`. |
| String enums with repeated names across types | The generator disambiguates conflicting constructors inside the Bend module. Each encoder emits the original enum value. |
| URL-encoded form bodies | Scalar properties and repeated keys for scalar arrays. An action can take `Form.Submission<Gen.Registration>` to handle field errors itself. With a plain record BWF returns 422 on invalid input. |
| Live validation | A POST with matching 200 and 422 HTML or JSON validation responses and no custom headers on these responses enables [live validation](form-validation.md). URL-encoded and JSON bodies can share one schema. JSON exposes a validity flag and a list of field names, stable codes and translated messages. Set `x-bwf-live-validation: false` to keep the ordinary action. |
| Repeated query keys | Form-style exploded arrays of scalars preserve order. Absence and a present empty string are distinct. |
| Request and response headers | Scalar values use typed records. Required headers have required fields. Response header names are case-insensitive and text values exclude invalid control characters. |
| Response status classes | Exact codes, classes and default responses have distinct constructors. Dynamic statuses carry a proof that no more specific response matched. |
| Constrained JSON collections | Checked constructors enforce minItems and maxItems. uniqueItems also works for string, boolean and integer items. |
| Composed JSON records | Compatible open record intersections merge required fields. Required distinct string literals can select an object union branch; an explicit discriminator must agree. |

## Opt-in checks

Use `x-bwf-validate-format: true` next to a string schema's `format` to
apply the same predicate to literals and decoded values. BWF supports
`uuid` (8-4-4-4-12 hex), `ipv4`, `email` (ASCII dot-atom and domain labels),
`date`, `time` and `date-time`. Times require seconds and a UTC designator
or numeric offset. Leap seconds and quoted email local parts are outside
this subset. BWF rejects unsupported asserted formats at generation time.

On an operation, `x-bwf-response-formats: {'201': json, '303': html}` binds
each listed status to one negotiated representation. In Journal, publication
returns JSON with 201 or redirects a browser with 303. The generated response
type takes the representation as an index. A bound constructor requires an
erased proof, supplied with `Unit{}` inside the matching branch. Using it
in the opposite branch fails type checking. Unlisted statuses stay available
to both branches. The client still chooses its representation at request time.

## Known boundaries

- Authentication schemes other than the BWF session cookie, nonempty scope lists, document webhooks, callbacks, general cookie parameters and multipart file bodies require further framework support.
- Response content negotiation supports `text/html` with `application/json` for the same status. A single concrete JSON media type can also use an application subtype with the `+json` suffix.
- In a project route, add `format: Accept.Representation` immediately after the context in `action` to select a status by format, such as a 303 redirect for HTML and a 204 for JSON. BWF recognizes the parameter by type and returns 406 before the action if neither format is acceptable. A fixed response without this parameter does not require HTML or JSON. Live validation already selects its format from the 200 and 422 responses.
- Scalar query values and simple form-style repeated query keys are supported. Nested bracket-based forms and deepObject arrays such as Stripe's expand are outside the standard subset.
- Recursive types, external documents, arbitrary intersections, overlapping untagged object unions, and active readOnly/writeOnly constraints remain outside the supported model. OpenAPI 3.0 is interpreted strictly. A nullable flag with no type at the same level does not override the referenced schema.
- Validation covers homogeneous scalar enums of strings, integers and booleans, scalar constants of those types in 3.1, literal substring/prefix/suffix/exact patterns, the slug pattern and integer intervals. Arbitrary ECMAScript regexes, decimal multipleOf and general JSON structural uniqueness require additional implementation. Integral JSON numbers support fractional and exponent spellings, with up to 4,096 appended zeros when expanding an exponent.
- The application-facing choices and concrete examples are documented in [Choix de conception OpenAPI](openapi-design.fr.md).
- Inventory entries record the first blocking diagnostic for each isolated case. An API may have several independent blockers. Sampling and seeded tests cannot establish compatibility with every OpenAPI document.

## Reproduce the corpus run

The inputs are upstream API descriptions pinned by Git commit. Only the initial downloads use the network. The probes never invoke a described endpoint.

```sh
mkdir -p build/openapi-corpus
curl -fsSL https://raw.githubusercontent.com/github/rest-api-description/d560905bbf50d79e40d6a006ce2e5834cfd86a31/descriptions-next/api.github.com/api.github.com.json -o build/openapi-corpus/github31.json
curl -fsSL https://raw.githubusercontent.com/stripe/openapi/a8f2a259ab96578fa3475562e91614d420283530/openapi/spec3.json -o build/openapi-corpus/stripe.json
shasum -a 256 build/openapi-corpus/github31.json build/openapi-corpus/stripe.json
tests/run-bend OpenApiCorpus build/openapi-corpus/github31.json build/openapi-corpus/stripe.json --verify-bend --report build/openapi-corpus/verified.json --schema-issues build/openapi-corpus/schema-issues.json
for seed in 1729 27701 41083 65537; do
  tests/run-bend OpenApiFuzz --generate-only --seed "$seed" --schemas 2500 || exit 1
done
tests/run-bend OpenApiFuzz --seed 1729 --schemas 2500 --bend-schemas 20
```

| Input | SHA-256 |
| --- | --- |
| GitHub 3.1 | `815458acec192fa555b3d2ae66c7e413c165ce28819a551da831fffcd937b62f` |
| Stripe 3.0 | `7cff4cc46d0654101a36a3302f7544640f5f73e4f3cad6f264f0e23c19fa1776` |

The inventory checks the full document, then each operation with its inherited operation policies and component graph, then each component as both a request and a response. A separate wire-only operation probe removes the security requirement to reveal subsequent serialization blockers. Isolated operations omit document-level webhooks. Inventory counts measure Bend source generation. The nested audit evaluates each inline schema as an independent JSON codec and records failures by JSON Pointer. This reveals inner constraints behind a rejected endpoint. A constraint used inside a supported parent can have different support when considered alone. The optional Bend probes compile selected real components and check acceptance, rejection and JSON round trips. The seeded test builds fresh schemas, shuffles named URL parameters, and exercises generated codecs with concrete valid and invalid inputs. Its comparison distinguishes booleans from numbers and compares decimal values without conversion to binary floating point. The framework test suite runs a smaller seed by default.

### Published results for the pinned inputs

| Input | Operations generating source, before → after | Components generating both codecs, before → after | First whole-document blocker |
| --- | --- | --- | --- |
| GitHub REST 3.1 | 584 → 944 of 1,281 | 667 → 709 of 995 | Webhooks |
| Stripe 3.0 | 0 → 0 of 612 | 1,142 → 1,314 of 1,538 | Required authentication |

These measurements predate the port of the test tools to Bend. The measured revision retained every isolated operation and component generated by the preceding revision. In Stripe's separate wire-only probe, the first failure was the form schema or encoding on 312 operations, serialization of expand on 217, and serialization of created on 49.

The nested audit visited 49,289 GitHub schema locations and recorded 1,787 diagnostics. It visited 28,880 Stripe locations and recorded 2,786 diagnostics. These figures count occurrences, including repeated schemas and references.

Across four seeds, the published run accepted 10,000 generated contracts. The URL checks validated 10,000 parameter permutations and rejected 20,000 unknown-key or duplicate-key variants. Two extended runs executed 928 JSON cases in Bend (579 with seed 1729 and 349 with seed 27701). The component probes executed 30 Bend cases across GitHub's `simple-user`, `rate-limit` and `basic-error`, and Stripe's `address`, `billing_details` and `invoice_setting_custom_field`. The Bend test generator uses its own deterministic sequence, so a historical seed selects a different sample after the port.
