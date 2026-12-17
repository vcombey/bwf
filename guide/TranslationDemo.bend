import Base
import bend-web-framework@0.1.2.0/Html.bend as Html
import bend-web-framework@0.1.2.0/Text.bend as Text
import bend-web-framework@0.1.2.0/I18n.bend as I18n
import ./messages.mf2.json as Messages
import ./Guide.openapi.yaml as Api

def preview(+language: String) -> Html.Html:
  +locale = I18n.preferred(~Messages.Locale, ~Messages.locale_from_code, Messages.default_locale(), language)
  +code = Messages.locale_code(locale)
  <div class="translation-result" data-language={language}>
    <code>{ "lang=\"" ++ code ++ "\"" }</code>
    <strong lang={code}>
      <span data-count="0">{Messages.comment_count(locale, "Observatory notes", 0n)}</span>
      <span data-count="1">{Messages.comment_count(locale, "Observatory notes", 1n)}</span>
      <span data-count="1234">{Messages.comment_count(locale, "Observatory notes", 1234n)}</span>
    </strong>
  </div>

def section() -> Html.Html:
  slug : Api.ChapterSlugSegment = Api.ChapterSlugSegment{"traductions", Unit{}}
  <section class="selling-point point-translations" id="translations" aria-labelledby="translations-title">
    <div class="wrap point-layout">
      <div class="point-copy">
        <p class="point-name">Typed translations</p>
        <h2 id="translations-title">Catch missing translations at build time.</h2>
        <p>Import a MessageFormat 2 catalog and each message becomes a typed Bend function. If a translation drops a key or changes an argument’s type, the build fails.</p>
        <a class="point-link" href={url("/chapitres/{slug}")}>Read the translation guide</a>
      </div>
      <div class="example translation-demo">
        <p class="file-name">messages.mf2.json</p>
        <pre tabindex="0" aria-label="English comment count message in MessageFormat 2"><code><span class="code-fn">comment_count</span>{"\n"}<span class="code-key">.input</span>{" {$article "}<span class="code-type">:string</span>{"}\n"}<span class="code-key">.input</span>{" {$count "}<span class="code-type">:integer</span>{"}\n"}<span class="code-key">.match</span>{" $count\n"}<span class="code-literal">0</span>{"    {{No comments on {$article}}}\n"}<span class="code-literal">one</span>{"  {{One comment on {$article}}}\n"}<span class="code-literal">*</span>{"    {{{$count} comments on {$article}}}"}</code></pre>
        <p class="file-name">TranslationDemo.bend</p>
        <pre tabindex="0" aria-label="Call the generated message with a String and a Nat"><code><span class="code-key">import</span>{" ./messages.mf2.json "}<span class="code-key">as</span>{" Messages\n\n"}<span class="code-tag">{"<strong>"}</span>{"\n  {"}<span class="code-fn">Messages.comment_count</span>{"(locale, \"Observatory notes\", 1234n)}\n"}<span class="code-tag">{"</strong>"}</span>{"\n\n"}<span class="code-comment">{"# \"1234\" fails type checking. count requires Nat."}</span></code></pre>
        <div class="translation-options">
          <fieldset class="translation-locales">
            <legend>Accept-Language</legend>
            <label><input type="radio" name="translation-language" value="en" checked />en</label>
            <label><input type="radio" name="translation-language" value="fr-CA" />fr-CA</label>
          </fieldset>
          <fieldset class="translation-locales">
            <legend>Comment count</legend>
            <label><input type="radio" name="translation-count" value="0" />0</label>
            <label><input type="radio" name="translation-count" value="1" />1</label>
            <label><input type="radio" name="translation-count" value="1234" checked />1234</label>
          </fieldset>
        </div>
        <div aria-live="polite" aria-atomic="true">
          {preview("en")}{preview("fr-CA")}
        </div>
      </div>
    </div>
  </section>
