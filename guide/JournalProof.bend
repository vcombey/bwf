import Base
import ../libs/html/Html.bend as Html
import ../libs/http/Text.bend as Text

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
          <pre tabindex="0" aria-label="Article publication controller"><code><span class="code-key">def</span> <span class="code-fn">action</span>{"(context: Controller.SignedIn,\n           format: Accept.Representation,\n           input: Api.ArticleForm)\n    -> IO(Api.ArticlePublicationResponse<format>):\n  "}<span class="code-comment"># Invalid drafts return 422 before any insert.</span>{"\n  publish("}<span class="contract-input proof-value">Draft.prepare(input)</span>{", context, format)"}</code></pre>
          <p class="file-name">LAWS.bend</p>
          <pre class="journal-law" tabindex="0" aria-label="Draft publication law"><code><span class="code-key">law</span> <span class="code-fn">invalid_draft_cannot_publish</span>{":\n  "}<span class="code-comment"># A failed validation must produce the 422 response without writing.</span>{"\n  "}<span class="code-key">for</span>{" context: "}<span class="code-type">Controller.SignedIn</span>{"\n  "}<span class="code-key">for</span>{" format: Accept.Representation\n  "}<span class="code-key">for</span>{" input: "}<span class="code-type">Api.ArticleForm</span>{"\n  "}<span class="code-key">for</span>{" invalid: {None{} == Draft.prepare(input)\n    : Maybe<&2, Api.ArticleForm>}\n  {ArticleCreate.action(context, format, input)\n    == rejected_publication(format)\n    : IO(Api.ArticlePublicationResponse<format>)}"}</code></pre>
        </article>
        <article class="example contract-demo proof-example" aria-label="Passwords need at least eight characters" data-feature-animation data-animation-duration="4900" data-mismatch-type="6n" data-failed-status="Proof failed">
          <div class="contract-heading">
            <p class="file-name">Model/Account/Validation.bend</p>
            <span class="contract-status">Proof passed</span>
          </div>
          <pre tabindex="0" aria-label="Password validator"><code><span class="code-key">def</span> <span class="code-fn">valid_password</span>{"(+password: String) -> Bool:\n  "}<span class="code-comment"># Reject passwords shorter than 8 characters.</span>{"\n  Nat.is_ge(String.length(password), "}<span class="contract-input proof-value">8n</span>{")\n    && Nat.is_le(String.length(password), 256n)"}</code></pre>
          <p class="file-name">LAWS.bend</p>
          <pre class="journal-law" tabindex="0" aria-label="Password length law"><code><span class="code-key">law</span> <span class="code-fn">password_requires_eight_characters</span>{":\n  "}<span class="code-comment"># Prove rejection for every password shorter than 8 characters.</span>{"\n  "}<span class="code-key">for</span>{" password: "}<span class="code-type">String</span>{"\n  "}<span class="code-key">for</span>{" too_short: {False{}\n    == Nat.is_ge(String.length(password), 8n)\n    : Bool}\n  {Account.valid_password(password)\n    == False{} : Bool}"}</code></pre>
        </article>
      </div>
    </div>
  </section>
