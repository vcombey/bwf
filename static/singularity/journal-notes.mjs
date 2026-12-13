// Anchor the tour to declarations in the actual sources, never to fixed line numbers.
export const tour = [
  ['Registration', 'routes/register/post.bend', /^def validate/],
  ['OpenAPI', 'openapi.yaml', /^    NewPassword:/],
  ['Generated types', 'Gen/Api.bend', /^  NewPassword\{value: /],
  ['HTMX', 'routes/register/get.bend', /BWF-Validate/],
  ['Translations', 'routes/register/get.bend', /^def username_message/],
  ['TypedSQL', 'routes/articles/post.bend', /sql """/],
  ['Auto Refresh', 'routes/get.bend', /Live\.autoRefreshWith/],
  ['MCP', 'openapi.yaml', /x-bwf-mcp: true/],
  ['Proofs', 'PROOF.bend', /^def Laws\.json_is_never_an_htmx_fragment/],
]

const rules = [
  [/^def validate\(/, 'One validation path', 'Partial checks and submissions share validate. Only a complete, accepted input can reach action.'],
  [/^  GenApi\.fields_/, 'Field rules', 'The generated function combines OpenAPI checks with Journal’s own rules. Form.keep accepts an already validated field unchanged.'],
  [/^def BusinessError\(/, 'Business errors', 'The field determines which additional errors are possible. Empty means there is no extra business rule for that field.'],
  [/^def action\(.*Controller\.SignedIn/, 'Signed-in action', 'The controller receives an authenticated context. The route’s access policy is declared in openapi.yaml.'],
  [/^def action\(.*GenApi\.Registration\)/, 'Validated account', 'Registration contains checked values. Follow the highlighted type to inspect the record generated from OpenAPI.'],
  [/Fail\{Form\.Business\{/, 'Write conflict', 'A conflict during the write can still be reported against the relevant form field. The view handles the same typed error.'],
  [/Auth\.hash\(/, 'Password storage', 'Journal hashes the validated password before writing the account. The database receives the hash.'],
  [/Contract\.SignIn\{/, 'Sign-in', 'A successful registration creates a session and returns a redirect to a typed destination.'],
  [/^    NewPassword:|writeOnly: true/, 'Write-only input', 'Journal declares its password constraints here. BWF omits write-only values when it rebuilds the form after a failed submission.'],
  [/^\s+(minLength|maxLength):/, 'Length constraint', 'BWF uses this bound for the HTML input and for server validation. Open Gen/Api.bend to see the generated predicate.'],
  [/^\s+operationId:/, 'Operation ID', 'This name connects the route to generated request types, response constructors and URL helpers.'],
  [/^\s+x-bwf-access:/, 'Access policy', 'The operation declares who can call it. BWF uses that policy to choose the controller context.'],
  [/^\s+x-bwf-mcp: true/, 'MCP tool', 'Journal exposes this OpenAPI operation as a tool for AI clients. The tool shares the operation’s schema and access policy.'],
  [/-proof: Url\.Proof\(/, 'Proof-carrying value', 'The proof depends on the exact value stored here. Bend checks the predicate at construction and erases the proof at runtime.'],
  [/^def valid_\w+\(/, 'Generated predicate', 'BWF derives this test from the schema. The same predicate appears in the checked value’s proof type.'],
  [/^def fields_\w+\(/, 'Generated validator', 'Each field rule receives a checked value and can return a business error specific to that field.'],
  [/^def \w+_message\(error: Form\.Reason/, 'Explicit translations', 'Journal matches each failure to a generated message. Bend checks the message name and its arguments against the catalogue.'],
  [/Form\.Broken\{/, 'Input error', 'The input failed decoding or a schema constraint. The view chooses the message and can pass along a bound such as the minimum length.'],
  [/Form\.Denied\{/, 'Business rule', 'Journal handles a rejection from its own field rule here. An Empty error type makes this branch impossible.'],
  [/BWF-Validate/, 'Partial validation', 'HTMX posts to the same route with this field name in a header. BWF validates it and returns the form without running the write action.'],
  [/hx-select=/, 'Targeted feedback', 'HTMX selects the feedback element from the response and swaps just that element on the page.'],
  [/hx-trigger=/, 'Validation timing', 'The HTML specifies when to send the request, for instance after a pause in typing or when focus leaves the field.'],
  [/hx-(delete|post|swap|target)=/, 'HTMX interaction', 'These attributes control the request and what happens to its response. Journal can update an element without reloading the whole page.'],
  [/<form .*action=\{url\(/, 'Typed form', 'BWF checks the form action and named controls against the route contract. The developer writes the markup.'],
  [/url\("\//, 'Checked URL', 'BWF resolves this route and its path parameters when compiling the template.'],
  [/GenMessages\.Locale|"locales":/, 'Typed locales', 'The catalogue defines the supported locales and messages. Gen/Messages.bend makes both available to the view as Bend types.'],
  [/<ui-| -> Html\.Html:/, 'BSX view', 'HTML lives inside a Bend function. Expressions in braces insert typed values or compose another view.'],
  [/Live\.autoRefreshWith/, 'Auto Refresh', 'Journal associates the feed with a viewer-specific refresh filter. Relevant changes can refresh the feed while the page stays open.'],
  [/sql """/, 'Checked PostgreSQL', 'BWF checks this query against the migrated schema at build time and derives its result type. The SQL stays next to the calling code.'],
  [/\$\{\w+\}/, 'Bound parameter', 'BWF binds each expression as a query parameter. Its Bend type must match the SQL type at that position.'],
  [/Sql\.Id</, 'Table-specific ID', 'The table name is part of the identifier type. An ID for a different table will fail type checking.'],
  [/Accept\.Json\{/, 'Content negotiation', 'The same action can return a JSON response to an API client or an HTML response to a browser.'],
  [/^law /, 'Application law', 'This declaration states a property of Journal in Bend. Look for the matching definition in PROOF.bend.'],
  [/^def Laws\./, 'Checked proof', 'This definition proves the named property from LAWS.bend. Bend checks that its result satisfies the stated equality.'],
  [/^CREATE TABLE/i, 'Database migration', 'Journal builds its schema from migrations. BWF also applies them to an isolated database to check the application’s queries.'],
  [/^import .*Gen\//, 'Generated module', 'This is a regular relative Bend import. Follow the path to inspect the generated code.'],
]

export function explanation(path, line) {
  if (path.endsWith('.bend') && line.trimStart().startsWith('"')) return
  return rules.find(([pattern]) => pattern.test(line))?.slice(1)
}
