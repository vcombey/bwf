import Base
import bend-web-framework@0.1.2.0/Html.bend as Html
import bend-web-framework@0.1.2.0/Text.bend as Text

def section() -> Html.Html:
  <section class="selling-point point-proofs" id="proofs" aria-labelledby="proofs-title">
    <div class="wrap">
      <div class="point-copy">
        <p class="point-name">Dependent types</p>
        <h2 id="proofs-title">Let your agent prove laws about your code.</h2>
        <p>With dependent types, you can prove that a rule holds for every valid input, even when there are infinitely many possible inputs. Write the rule in <code>LAWS.bend</code> and let Bend check your agent’s proof.</p>
      </div>
      <div class="proof-examples">
        <article class="example contract-demo proof-example" aria-label="Invalid drafts never reach the database" data-feature-animation data-animation-duration="4900" data-mismatch-type="None{}" data-failed-status="Proof failed">
          <div class="contract-heading">
            <p class="file-name">Form.bend · finish_step</p>
            <span class="contract-status">Proof passed</span>
          </div>
          <pre tabindex="0" aria-label="Article publication controller"><code><span class="code-comment"># On submission, both checks must succeed.</span>{"\n  match scope assembled step:\n    # …\n    case Submit{} "}<span class="contract-input proof-value">{"Some{_}"}</span>{" Step{Some{account},Nil{}}:\n      do IO<Decision<R>>:\n        result : Result<&2,&2,Issue<F,E>,R> <- action(ctx,account)\n        return committed(F,E,R,result,present)\n    case Submit{} _ Step{_,issues}:\n      do IO<Decision<R>>:\n        return FeedbackResponse{False{},present(issues)}"}</code></pre>
          <p class="file-name">LAWS.bend</p>
          <pre class="journal-law" tabindex="0" aria-label="Draft publication law"><code><span class="code-key">law</span> <span class="code-fn">invalid_draft_cannot_publish</span>{":\n  for format: Accept.Representation\n  for context: Controller.SignedIn\n  for draft: Maybe<&2, Gen.ArticleForm>\n  for issues: List<&2, Form.Issue<Gen.ArticleFormField, Draft.BusinessError>>\n  for present: List<&2, Form.Issue<Gen.ArticleFormField, Draft.BusinessError>> -> Form.Output\n  for action: Controller.SignedIn -> Gen.ArticleForm -> IO(Gen.CreateArticleResult(Draft.BusinessError, format))\n  {Form.finish_step(Controller.SignedIn, Gen.ArticleFormField, Gen.CreateArticleResponse<format>,\n    Draft.BusinessError, Gen.ArticleForm, Form.Submit{}, context, None{}, Form.Step{draft, issues}, present, action)\n    == IO.pure(Form.Decision<Gen.CreateArticleResponse<format>>, Form.FeedbackResponse{False{}, present(issues)})\n    : IO(Form.Decision<Gen.CreateArticleResponse<format>>)}"}</code></pre>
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
          <pre class="journal-law" tabindex="0" aria-label="Password length law"><code><span class="code-key">law</span> <span class="code-fn">password_requires_eight_characters</span>{":\n  "}<span class="code-comment"># Prove rejection for every password shorter than 8 characters.</span>{"\n  "}<span class="code-key">for</span>{" password: "}<span class="code-type">String</span>{"\n  "}<span class="code-key">for</span>{" too_short: {False{}\n    == Nat.is_ge(String.length(password), 8n)\n    : Bool}\n  {Gen.valid_NewPassword(password)\n    == False{} : Bool}"}</code></pre>
        </article>
      </div>
    </div>
  </section>
