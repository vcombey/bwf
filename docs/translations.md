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

Import the catalog in a Bend module or BSX view.

```bend
import Base
import ./messages.mf2.json as Messages

def summary(locale: Messages.Locale, count: Nat) -> String:
  Messages.article_count(locale, count)
```

Install the framework build dependencies with `npm ci` from the BWF checkout.
Run `scripts/bwf check` to verify the catalog and its callers. Every locale
must define the same message keys and named inputs with the same types. Each
message generates a function whose first argument is a `Locale`. Additional
arguments appear in alphabetical order by MF2 input name. Interpolate the
returned string in BSX to apply ordinary HTML escaping.

The supported MessageFormat 2 subset includes plain text, declared `:string`
and `:integer` inputs, and a single cardinal match on an integer. BWF maps
`:integer` to Bend `Nat`. Match keys can be exact natural numbers, CLDR
plural categories, or the required wildcard `*`. BWF formats integers with
the locale's default digits and separators from pinned Unicode CLDR data.
The build rejects features outside this subset, including formatter options,
dates, rich markup, and matches with multiple selectors.

Use `Messages.default_locale()` for the application default and
`Messages.locale_from_code(tag)` for an exact language tag. Pass that
resolver to `Bwf.I18n.preferred` to choose from an `Accept-Language` header by
quality weight, including regional fallback. To render navigation in the
selected locale, pass a layout that captures it to
`Router.dispatch_with_layout`. See the
[Journal route bindings](../examples/canonical/RouteBindings.bend).

The build compiles the catalog and plural rules into Bend. Deploy the
generated application artifact as usual. Message rendering uses the same
Bend functions on Bun and native targets.
