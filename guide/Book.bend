import Base
import ./Guide.openapi.yaml as Api
import bend-web-framework@0.1.1.0/Html.bend as Html

type Section is Data:
  Section{id: String, title: String, body: Html.Html}

type Chapter is Data:
  Chapter{slug: Api.ChapterSlugSegment, title: String, intro: String, sections: List<&2, Section>}

type Part is Data:
  Part{id: String, title: String, chapters: List<&2, Chapter>}
