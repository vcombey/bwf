import Base
import bend-web-framework@0.1.0.0/Html.bend as Html
import bend-web-framework@0.1.0.0/Text.bend as Text

def section() -> Html.Html:
  <section class="selling-point point-proofs" id="proofs" aria-labelledby="proofs-title">
    <div class="wrap">
      <div class="point-copy">
        <p class="point-name">Dependent types</p>
        <h2 id="proofs-title">Let your agent prove laws about your code.</h2>
        <p>With dependent types, you can prove that a rule holds for every valid input, even when there are infinitely many possible inputs. Write the rule in <code>LAWS.bend</code> and let Bend check your agent’s proof.</p>
      </div>
      <div class="proof-examples">
        <article class="example contract-demo proof-example" aria-label="Invalid drafts never reach the database" data-feature-animation data-animation-duration="4900" data-mismatch-type="Some{input}" data-failed-status="Proof failed">
          <div class="contract-heading">
            <p class="file-name">routes/articles/post.bend</p>
            <span class="contract-status">Proof passed</span>
          </div>
          <pre tabindex="0" aria-label="Article publication controller"><code><span class="code-key">def</span> <span class="code-fn">action</span>{"(context: Controller.SignedIn,\n           format: Accept.Representation, fragment: Bool,\n           submission: Form.Submission<GenApi.ArticleForm>)\n    -> IO(GenApi.ArticlePublicationResponse<format>):\n  match submission:\n    case Form.Accepted{+input}:\n      publish("}<span class="contract-input proof-value">Draft.prepare(input)</span>{", input, context, format, fragment)\n    case Form.Rejected{values, errors}:\n      do IO<GenApi.ArticlePublicationResponse<format>>:\n        return rejected(format, fragment, values, errors)"}</code></pre>
          <p class="file-name">LAWS.bend</p>
          <pre class="journal-law" tabindex="0" aria-label="Draft publication law"><code><span class="code-key">law</span> <span class="code-fn">invalid_draft_cannot_publish</span>{":\n  for context: Controller.SignedIn\n  for format: Accept.Representation\n  for fragment: Bool\n  for input: GenApi.ArticleForm\n  for invalid: {None{} == Draft.prepare(input)\n    : Maybe<&2, GenApi.ArticleForm>}\n  {ArticleCreate.action(context, format, fragment, Form.Accepted{input})\n    == rejected_publication(format, fragment, input)\n    : IO(GenApi.ArticlePublicationResponse<format>)}"}</code></pre>
        </article>
        <article class="example contract-demo proof-example" aria-label="Passwords need at least eight characters" data-feature-animation data-animation-duration="4900" data-mismatch-type="6" data-failed-status="Proof failed">
          <div class="contract-heading">
            <p class="file-name">openapi.yaml</p>
            <span class="contract-status">Proof passed</span>
          </div>
          <pre tabindex="0" aria-label="Password schema"><code><span class="code-fn">NewPassword</span>{":\n  type: string\n  format: password\n  writeOnly: true\n  minLength: "}<span class="contract-input proof-value">8</span>{"\n  maxLength: 256\n\n"}<span class="code-comment"># BWF generates the checked type and constructor.</span></code></pre>
          <p class="file-name">Generated Bend</p>
          <pre tabindex="0" aria-label="Generated password type"><code><span class="code-key">type</span> <span class="code-type">NewPassword</span>{" is Data:\n  NewPassword{value: String,\n    -proof: Url.Proof(valid_NewPassword(value))}"}</code></pre>
          <p class="file-name">LAWS.bend</p>
          <pre class="journal-law" tabindex="0" aria-label="Password length law"><code><span class="code-key">law</span> <span class="code-fn">password_requires_eight_characters</span>{":\n  "}<span class="code-comment"># Prove rejection for every password shorter than 8 characters.</span>{"\n  "}<span class="code-key">for</span>{" password: "}<span class="code-type">String</span>{"\n  "}<span class="code-key">for</span>{" too_short: {False{}\n    == Nat.is_ge(String.length(password), 8n)\n    : Bool}\n  {GenApi.valid_NewPassword(password)\n    == False{} : Bool}"}</code></pre>
        </article>
      </div>
    </div>
  </section>
