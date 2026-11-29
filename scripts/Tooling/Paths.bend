import Base
import ./Syntax.bend as Lex
import ../../libs/http/Text.bend as Text

def name(parts: String & String) -> String:
  (last, _) = parts
  String.reverse(last)

def basename(path: String) -> String:
  name(Text.split_first(String.reverse(path), '/'))

def relative_parts(from: List<&2, String>, to: List<&2, String>) -> String:
  match from to:
    case Nil{} _: String.join(to, "/")
    case +a <> +xs +b <> +ys:
      Lex.select(String, String.eq(a, b), _ => relative_parts(xs, ys), _ =>
        String.repeat("../", List.length(&2, String, from)) ++ String.join(to, "/"))
    case _ Nil{}: String.join(List.replicate(String, List.length(&2, String, from), ".."), "/")

def parts(+path: String) -> List<&2, String>:
  Text.choose(List<&2, String>, String.eq(path, "/"), [], String.split(String.drop(path, 1n), '/'))

def relative(directory: String, path: String) -> String:
  +result = relative_parts(parts(directory), parts(path))
  Text.choose(String, String.starts_with(result, "."), result, "./" ++ result)
