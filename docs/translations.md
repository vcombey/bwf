# Translate an interface

Create a `messages.mf2.json` file next to your application entry or inside
`locales/`. Each locale maps Bend function names to standard
[MessageFormat 2](https://unicode.org/reports/tr35/tr35-messageFormat.html)
messages. The `default` locale defines the message contract.

```json
{
  "default": "en",
  "locales": {
    "en": {
      "sign_in": "Sign in",
      "article_count": ".input {$count :integer}\n.match $count\n0 {{No articles}}\none {{One article}}\n* {{{$count} articles}}"
    },
    "fr": {
      "sign_in": "Se connecter",
      "article_count": ".input {$count :integer}\n.match $count\n0 {{Aucun article}}\none {{Un article}}\n* {{{$count} articles}}"
    }
  }
}
```

For a catalog next to the entry point, import the generated module. For a secondary catalog, use its relative path, for example `import ./locales/messages.mf2.json as GenMessages`.

```bend
import Base
import ./Gen/Messages.bend as GenMessages

def summary(locale: GenMessages.Locale, count: Nat) -> String:
  GenMessages.article_count(locale, count)
```

Install the framework build dependencies with `npm ci` from the BWF checkout.
Run `scripts/bwf check` to verify the catalog and its callers. Every locale
must define the same message keys and named inputs with the same types. Each
message generates a function whose first argument is a `Locale`. Additional
arguments appear in alphabetical order by MF2 input name. Interpolate the
returned string in inline HTML to apply ordinary HTML escaping.

The supported MessageFormat 2 subset includes plain text, declared `:string`
and `:integer` inputs, and a single cardinal match on an integer. BWF maps
`:integer` to Bend `Nat`. Match keys can be exact natural numbers, CLDR
plural categories, or the required wildcard `*`. BWF formats integers with
the locale's default digits and separators from pinned Unicode CLDR data.
The build rejects features outside this subset, including formatter options,
dates, rich markup, and matches with multiple selectors.

## Choose the locale once per request

In [Journal](../examples/canonical/main.bend), `I18n.for_request` reads
`Accept-Language`, applies the quality weights and regional fallback and
returns a `GenMessages.Locale` from the catalog. Pass that value to the
layout and `GenRoutes.endpoints(locale)`.

```bend
+locale = I18n.for_request(~GenMessages.Locale, ~GenMessages.locale_from_code, GenMessages.default_locale(), request)
```

## Choose a message before rendering it

When a message depends on a validation error, match the typed error in
application code. Return a `GenMessages.Message` to keep the key and its
typed arguments together until the output format is known. With the
catalog above you can write the following function.

```bend
def article_summary(count: Nat) -> GenMessages.Message:
  GenMessages.ArticleCount{count}
```

`GenMessages.translate(locale, article_summary(3n))` returns the localized
text. `GenMessages.message_code(article_summary(3n))` returns
`"article_count"` in every locale. In [registration](../examples/canonical/routes/register/get.bend),
the view places translated text inside its own HTML. JSON validation
returns the same text together with the key and the field name.
Renaming a key exposed through the API changes its error code.

The build compiles the catalog and plural rules into Bend. Deploy the
generated application artifact as usual. Message rendering uses the same
Bend functions on Bun and native targets.
