import Base
import bend-web-framework@0.1.2.0/Htmx.bend as Htmx
import bend-web-framework@0.1.2.0/Html.bend as Html
import bend-web-framework@0.1.2.0/Static.bend as Static
import bend-web-framework@0.1.2.0/Text.bend as Text
import bend-web-framework@0.1.2.0/Json.bend as Json
import ../examples/canonical/Gen/Types.bend as JournalApi
import ./Browser.bend as Browser
import ./Guide.openapi.yaml as GuideApi

def swagger() -> Html.Html:
  <html lang="en" hx-boost="true">
    <head>
      <meta charset="utf-8" />
      <meta name="viewport" content="width=device-width, initial-scale=1" />
      {@Htmx.assets()}
      {@Html.script_module(Static.asset_path("guide.mjs"))}
      <title>Publish an article · Swagger UI</title>
      <link rel="stylesheet" href={Static.asset_path("swagger-ui/swagger-ui.css")} />
      <link rel="stylesheet" href={Static.asset_path("singularity/swagger-preview.css")} />
    </head>
    <body hx-history="false">
      <div id="swagger-ui" data-openapi={JournalApi.document_json()}></div>
    </body>
  </html>

def at(path: List<&2, String>, value: Json.Json) -> Json.Json:
  match path:
    case Nil{}: value
    case key <> rest: at(rest, Maybe.default(&2, Json.Json, Json.field(value, key), Json.Null{}))

def string(value: Json.Json) -> String:
  match value:
    case Json.Str{text}: text
    case _: ""

def example_fields(fields: List<&2, Sigma<&2, &2, String, _ => Json.Json>>) -> Html.Html:
  match fields:
    case Nil{}: Html.Fragment{[]}
    case (+key, value) <> +rest:
      <>{"\n        "}<span class="contract-token" data-type="form" data-link={key}>{Json.quote(key)}</span>{": " ++ Json.quote(string(value)) ++ Text.choose(String, List.is_empty(&2, Sigma<&2, &2, String, _ => Json.Json>, rest), "", ",")}{example_fields(rest)}</>

def example_body(value: Json.Json) -> Html.Html:
  match value:
    case Json.Obj{fields}: example_fields(fields)
    case _: Html.Fragment{[]}

def editor_form(result: Result<&2, &2, String, JournalApi.ArticleForm>, tags: String) -> Html.Html:
  match result:
    case Fail{error}: <p>{error}</p>
    case Done{JournalApi.ArticleForm{title, description, body, _}}:
      <form class="openapi-editor" method="post" action={url("/articles")}>
        <fieldset>
          <legend>New article</legend>
          <label data-type="form" data-link="title">Title<input type="text" name="title" value={title} readonly /></label>
          <label data-type="form" data-link="description">Description<input type="text" name="description" value={description} readonly /></label>
          <label data-type="form" data-link="body">Body<textarea name="body" rows="2" readonly>{body}</textarea></label>
          <label data-type="form" data-link="tags">Tags<input type="text" name="tags" value={tags} readonly /></label>
        </fieldset>
      </form>

def editor(+example: Json.Json) -> Html.Html:
  +tags = string(at(["tags"], example))
  editor_form(JournalApi.decode_ArticleForm([
    Text.Field{"title", string(at(["title"], example))},
    Text.Field{"description", string(at(["description"], example))},
    Text.Field{"body", string(at(["body"], example))},
    Text.Field{"tags", tags}]), tags)

def password_example(+schema: Json.Json) -> Html.Html:
  +low = Result.default(&2, &2, String, String, Json.render(at(["minLength"], schema)), "")
  +high = Result.default(&2, &2, String, String, Json.render(at(["maxLength"], schema)), "")
  <>
    <pre tabindex="0" aria-label="OpenAPI password schema"><code><span class="code-comment"># components / schemas</span>{"\n"}<span class="code-type" data-link-source="password">NewPassword</span>{":\n  "}<span class="code-key">type</span>{": string\n  "}<span class="code-key">format</span>{": password\n  "}<span class="code-key">writeOnly</span>{": true\n  "}<span class="code-key">minLength</span>{": "}<span class="code-literal" data-link-source="minLength">{low}</span>{"\n  "}<span class="code-key">maxLength</span>{": "}<span class="code-literal" data-link-source="maxLength">{high}</span></code></pre>
    <pre tabindex="0" aria-label="Generated Bend password type"><code><span class="code-comment"># Generated from openapi.yaml</span>{"\n"}<span class="code-key">def</span>{" valid_NewPassword(+value: String) -> Bool:\n  Nat.is_ge(String.length(value), "}<span class="code-literal" data-link="minLength">{low ++ "n"}</span>{") &&\n  Nat.is_le(String.length(value), "}<span class="code-literal" data-link="maxLength">{high ++ "n"}</span>{")\n\n"}<span class="code-key">type</span>{" "}<span class="code-type" data-link="password">NewPassword</span>{" is Data:\n  NewPassword{value: String,\n    -proof: "}<span class="code-type">Url.Proof</span>{"(valid_NewPassword(value))}"}</code></pre>
  </>

def demo() -> Html.Html:
  +spec = Result.default(&2, &2, String, Json.Json, Json.parse(JournalApi.document_json()), Json.Null{})
  +path : String = "/articles"
  +operation = at(["paths", path, "post"], spec)
  +name = string(at(["operationId"], operation))
  body_ref = string(at(["requestBody", "$ref"], operation))
  +example = at(["content", "application/x-www-form-urlencoded", "example"], at(String.split(String.drop(body_ref, 2n), '/'), spec))
  <div class="example contract-demo openapi-demo" data-feature-animation data-animation-duration="5300" data-cycle-errors data-mismatch-type="String">
    <div class="openapi-contract contract-source">
      <div class="contract-heading">
        <span class="file-name">openapi.yaml</span>
        <span class="contract-status">Type check succeeded</span>
      </div>
      <div class="openapi-contract-code">
        {password_example(at(["components", "schemas", "NewPassword"], spec))}
        <pre tabindex="0" aria-label="OpenAPI operation"><code><span class="code-key">paths</span>{":\n  "}<span class="code-string link-route" data-link-source="route">/articles</span>{":\n    "}<span class="code-key">post</span>{":\n      "}<span class="code-key">operationId</span>{": "}<span class="contract-token" data-type="request" data-link-source="operation">{name}</span>{"\n      "}<span class="code-key">x-bwf-mcp</span>{": "}<span class="code-literal">{Result.default(&2, &2, String, String, Json.render(at(["x-bwf-mcp"], operation)), "")}</span>{"\n      "}<span class="code-key">x-bwf-response-type</span>{": "}<span class="contract-token" data-type="response" data-link-source="response">{string(at(["x-bwf-response-type"], operation))}</span>{"\n      "}<span class="code-key">requestBody</span>{":\n        "}<span class="code-key">$ref</span>{": "}<span class="code-string">{"'#/components/requestBodies/"}</span><span class="contract-token" data-type="request" data-link-source="request">ArticleForm</span>{"'"}</code></pre>
        <pre tabindex="0" aria-label="OpenAPI form schema"><code><span class="code-comment"># components / schemas</span>{"\n"}<span class="code-type">ArticleForm</span>{":\n  type: object\n  "}<span class="code-key">required</span>{": [title, description, body]\n  "}<span class="code-key">additionalProperties</span>{": false\n  "}<span class="code-key">properties</span>{":\n    "}<span class="contract-token" data-type="form" data-link-source="title">title</span>{": {$ref: '#/components/schemas/ArticleFormTitle'}\n    "}<span class="contract-token" data-type="form" data-link-source="description">description</span>{": {$ref: '#/components/schemas/ArticleFormDescription'}\n    "}<span class="contract-token" data-type="form" data-link-source="body">body</span>{": {$ref: '#/components/schemas/ArticleFormBody'}\n    "}<span class="contract-token" data-type="form" data-link-source="tags">tags</span>{": {type: "}<span class="code-type">string</span>{", maxLength: 1024}\n\n"}<span class="code-type">ArticleFormTitle</span>{":\n  $ref: '#/components/schemas/ArticleTitle'\n  minLength: 1\n  maxLength: 200\n\n"}<span class="code-type">ArticleTitle</span>{":\n  $ref: './Gen/Db.openapi.yaml#/components/schemas/ArticleTitle'"}</code></pre>
      </div>
    </div>
    <div class="openapi-boxes">
      <div class="openapi-box openapi-swagger">
        {Browser.header(<span class="link-route" data-link="route">openapi.yaml</span>, url("/openapi-preview"), "#/Articles/createArticle", "Open the Journal API in Swagger UI in a new tab")}
        <iframe title="Swagger UI · Publish an article" src={url("/openapi-preview")} loading="lazy"></iframe>
      </div>
      <div class="openapi-box openapi-form openapi-checked">
        <div class="contract-heading">
          <p class="file-name">routes/editor/get.bend</p>
        </div>
        {editor(example)}
        <pre class="openapi-form-code" tabindex="0" aria-label="HTML form for publishing an article"><code><span class="code-tag">{"<form"}</span>{" method=\"post\"\n  action="}<span class="code-var">{"{url("}</span><span class="code-string link-route" data-link="route">{"\"" ++ path ++ "\""}</span><span class="code-var">{")}"}</span><span class="code-tag">{">"}</span>{"\n  "}<span class="code-tag">{"<input"}</span>{" name=\""}<span class="contract-token contract-input contract-destination" data-type="form" data-link="title" data-invalid-value="headline" data-error-label="Unknown form field">title</span>{"\" required />\n  "}<span class="code-tag">{"<input"}</span>{" name=\""}<span class="contract-token" data-type="form" data-link="description">description</span>{"\" required />\n  "}<span class="code-tag">{"<textarea"}</span>{" name=\""}<span class="contract-token" data-type="form" data-link="body">body</span>{"\" required></textarea>\n  "}<span class="code-tag">{"<input"}</span>{" name=\""}<span class="contract-token" data-type="form" data-link="tags">tags</span>{"\" />\n"}<span class="code-tag">{"</form>"}</span></code></pre>
        <p class="form-diagnostic">Unknown form field <code>"headline"</code> for <code>createArticle</code></p>
      </div>
      <div class="openapi-box contract-target openapi-checked">
        <div class="contract-heading">
          <p class="file-name">routes/articles/post.bend</p>
        </div>
        <pre tabindex="0" aria-label="Generated Bend type and article controller"><code><span class="code-comment"># Generated from openapi.yaml</span>{"\n"}<span class="code-key">type</span>{" ArticleForm is Data:\n  ArticleForm{\n    "}<span class="contract-token" data-type="form" data-link="title">title</span>{": ArticleFormTitle,\n    "}<span class="contract-token" data-type="form" data-link="description">description</span>{": ArticleFormDescription,\n    "}<span class="contract-token" data-type="form" data-link="body">body</span>{": ArticleFormBody,\n    "}<span class="contract-token" data-type="form" data-link="tags">tags</span>{": Maybe<&2, ArticleFormTags>\n  }\n\n"}<span class="code-key">import</span>{" ../../Gen/Types.bend as Gen\n"}<span class="code-key">def</span>{" action(\n  context: "}<span class="code-type">Controller.SignedIn</span>{",\n  format: Accept.Representation,\n  input: "}<span class="contract-token contract-input" data-type="request" data-link="request" data-error-label="Controller expects ArticleForm">Gen.ArticleForm</span>{"\n) -> Action.Task<"}<span class="contract-token" data-type="response" data-link="response">Gen.ArticlePublicationResponse</span>{">:\n  Controller.SignedIn{_, author, _} = context\n  Gen.ArticleForm{+title, description, body, tags} = input\n  # …"}</code></pre>
      </div>
      <article class="openapi-box" aria-labelledby="openapi-mcp-title">
        <div class="contract-heading">
          <h3 id="openapi-mcp-title" class="file-name">MCP</h3>
          <code>POST /mcp</code>
        </div>
        <pre tabindex="0" aria-label="MCP call to publish an article"><span class="code-comment"># Generated from openapi.yaml</span>{"\n"}<code>{"{\n  \"jsonrpc\": \"2.0\",\n  \"id\": 1,\n  \"method\": "}<span class="code-string">{"\"tools/call\""}</span>{",\n  \"params\": {\n    \"name\": "}<span class="contract-token" data-type="request" data-link="operation">{Json.quote(name)}</span>{",\n    \"arguments\": {\n      \"body\": {"}{example_body(example)}{"\n      }\n    }\n  }\n}"}</code></pre>
      </article>
    </div>
  </div>
