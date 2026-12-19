import Base
import ./Gen/Types.bend as Gen

def tools() -> List<&2, Gen.McpTool>:
  [
    Gen.McpArticle{},
    Gen.McpSearchArticles{},
    Gen.McpCreateArticle{}
  ]
