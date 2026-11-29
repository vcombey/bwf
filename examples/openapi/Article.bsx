import Base
import ../../libs/html/Html.bend as Html
import ../../libs/http/Text.bend as Text
import ../../docs/examples/articles.openapi.yaml as Api

def editor(+id: Api.ArticleId, page: Maybe<&2, Api.UpdateArticlePage>, order: Maybe<&2, Api.ArticleSort>) -> Html.Html:
  <>
    <a href={url("/articles/{id}")}>Lire</a>
    <form method="post" action={url("/articles/{id}?{page}&{order}")}>
      <input name="title" required />
      <button type="submit">Enregistrer</button>
    </form>
  </>

def main() -> String:
  Html.render(editor(Api.ArticleId{"mon-article", Unit{}}, Some{Api.UpdateArticlePage{2, Unit{}}}, Some{Api.Recent{}}))
