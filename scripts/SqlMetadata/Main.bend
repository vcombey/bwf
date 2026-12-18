import Base
import ../Tooling/Document.bend as Doc
import ./Cache.bend as Cache
import ./Postgres.bend as Pg
import ./Infer.bend as Infer
import ./Writes.bend as Writes
import ./Identity.bend as Identity
import ./Tree.bend as Tree
import ./Encode.bend as Encode
import ./Decode.bend as Decode
import ./Emit.bend as Emit
import ../SqlSyntax/Parser.bend as P
import ./Lower.bend as Lower
import ./Stage.bend as Stage
import ./Models.bend as Models
import ./QueryCompile.bend as Compile
import ../Tooling/JsonIO.bend as JsonIO
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json
import ../../libs/openapi/Url.bend as Url

def Reply() -> Type:
  Result<&1, &1, U32 & String, Json.Json>

def success(value: Json.Json) -> Json.Json:
  Json.Obj{[("ok", value)]}

def reply(result: Reply) -> Json.Json:
  match result:
    case Fail{(code, message)}: Json.Obj{[("error", Json.Str{message}), ("code", Json.Number{U32.show(code)})]}
    case Done{value}: success(value)

def invalid() -> Reply:
  Fail{(1, "Invalid PostgreSQL metadata request")}

def numbers(values: List<&2, Json.Json>) -> Result<&2, &2, String, List<&2, U32>>:
  match values:
    case Nil{}: Done{[]}
    case Json.Number{number} <> rest:
      do Result<&2, &2, String, List<&2, U32>>:
        value : U32 <- Url.parse_u32(number)
        tail : List<&2, U32> <- numbers(rest)
        return value <> tail
    case _: Fail{"Expected PostgreSQL type OIDs"}

def strings(values: List<&2, Json.Json>) -> Result<&2, &2, String, List<&2, Maybe<&2, String>>>:
  match values:
    case Nil{}: Done{[]}
    case Json.Str{text} <> rest:
      do Result<&2, &2, String, List<&2, Maybe<&2, String>>>:
        tail : List<&2, Maybe<&2, String>> <- strings(rest)
        return Some{text} <> tail
    case Json.Null{} <> rest:
      do Result<&2, &2, String, List<&2, Maybe<&2, String>>>:
        tail : List<&2, Maybe<&2, String>> <- strings(rest)
        return None{} <> tail
    case _: Fail{"PostgreSQL parameters must be strings or null"}

def cells(row: List<&2, Maybe<&2, String>>) -> List<&2, Json.Json>:
  match row:
    case Nil{}: []
    case Some{text} <> rest: Json.Str{text} <> cells(rest)
    case None{} <> rest: Json.Null{} <> cells(rest)

def table(rows: Pg.Rows) -> List<&2, Json.Json>:
  match rows:
    case Nil{}: []
    case row <> rest: Json.Arr{cells(row)} <> table(rest)

def query_reply(result: Result<&1, &1, U32 & String, Pg.Rows>) -> Reply:
  match result:
    case Fail{failure}: Fail{failure}
    case Done{rows}: Done{Json.Arr{table(rows)}}

def unsigned(value: U32) -> Json.Json:
  Json.Number{U32.show(value)}

def signed(+bits: U32) -> Json.Json:
  Text.choose(Json.Json, U32.is_ge(bits, 2147483648),
    Json.Number{"-" ++ U32.show(U32.sub(0, bits))}, unsigned(bits))

def type_numbers(types: List<&2, U32>) -> List<&2, Json.Json>:
  match types:
    case Nil{}: []
    case oid <> rest: unsigned(oid) <> type_numbers(rest)

def column_fields(verbose: Bool, +label: String, +oid: U32, relation: U32, index: U32) -> Json.Json:
  Text.choose(Json.Json, verbose,
    Json.Arr{[Json.Str{label}, unsigned(oid), unsigned(relation), signed(index)]},
    Json.Arr{[Json.Str{label}, unsigned(oid)]})

def metadata(columns: List<&2, Pg.Column>, +verbose: Bool) -> List<&2, Json.Json>:
  match columns:
    case Nil{}: []
    case Pg.Column{label, oid, relation, index} <> rest:
      column_fields(verbose, label, oid, relation, index) <> metadata(rest, verbose)

def description(fields: Pg.Description, verbose: Bool) -> Json.Json:
  (types, columns) = fields
  Json.Arr{[Json.Arr{type_numbers(types)}, Json.Arr{metadata(columns, verbose)}]}

def prepared_description(result: Result<&1, &1, U32 & String, Pg.Description>, verbose: Bool) -> Reply:
  match result:
    case Fail{failure}: Fail{failure}
    case Done{fields}: Done{description(fields, verbose)}

def after_deallocate(result: Result<&1, &1, U32 & String, Pg.Rows>,
                     sql: String, values: List<&2, U32>, verbose: Bool) -> IO(Compile.ResultOf(Pg.Description)):
  match result:
    case Fail{failure}:
      do IO<Compile.ResultOf(Pg.Description)>:
        return Fail{failure}
    case Done{_}: Pg.prepare(sql, values, verbose)

def prepare(sql: String, values: List<&2, U32>, verbose: Bool) -> IO(Compile.ResultOf(Pg.Description)):
  do IO<Compile.ResultOf(Pg.Description)>:
    deallocated : Compile.ResultOf(Pg.Rows) <- Pg.query("deallocate all")
    after_deallocate(deallocated, sql, values, verbose)

def describe(arguments: Result<&2, &2, String, List<&2, U32>>, sql: String, +verbose: Bool) -> IO(Reply):
  match arguments:
    case Fail{e}:
      do IO<Reply>:
        return Fail{(1, e)}
    case Done{values}:
      do IO<Reply>:
        shape : Compile.ResultOf(Pg.Description) <- prepare(sql, values, verbose)
        return prepared_description(shape, verbose)

def run_prepared(arguments: Result<&2, &2, String, List<&2, Maybe<&2, String>>>) -> IO(Reply):
  match arguments:
    case Fail{e}:
      do IO<Reply>:
        return Fail{(1, e)}
    case Done{values}:
      do IO<Reply>:
        result : Result<&1, &1, U32 & String, Pg.Rows> <- Pg.prepared(values)
        return query_reply(result)

def use_rows(-A: Type, outcome: Result<&1, &1, U32 & String, Pg.Rows>,
             next: Pg.Rows -> IO(Result<&1, &1, U32 & String, A>)) -> IO(Result<&1, &1, U32 & String, A>):
  match outcome:
    case Fail{failure}:
      do IO<Result<&1, &1, U32 & String, A>>:
        return Fail{failure}
    case Done{rows}: next(rows)

def formatted(rows: Pg.Rows) -> Result<&2, &2, String, List<&2, String>>:
  match rows:
    case Nil{}: Done{[]}
    case (Some{name} <> Nil{}) <> rest:
      do Result<&2, &2, String, List<&2, String>>:
        tail : List<&2, String> <- formatted(rest)
        return name <> tail
    case _: Fail{"Unexpected PostgreSQL type name response"}

def oid_strings(oids: List<&2, U32>) -> List<&2, String>:
  match oids:
    case Nil{}: []
    case oid <> rest: U32.show(oid) <> oid_strings(rest)

type Analyzed is Data:
  Analyzed{sql: String, tree: String}

def atomic_body(+sql: String, tree: String) -> Compile.ResultOf(Analyzed):
  +body = String.drop(sql, 13n)
  Text.choose(Compile.ResultOf(Analyzed), String.starts_with(sql, "BEGIN ATOMIC\n") && String.ends_with(sql, ";\nEND"),
    Done{Analyzed{String.trim(String.take(body, Nat.sub(String.length(body), 5n))), tree}},
    Fail{(2, "Unexpected PostgreSQL SQL body format")})

def analyzed(rows: Pg.Rows) -> IO(Compile.ResultOf(Analyzed)):
  match rows:
    case (Some{sql} <> Some{tree} <> Nil{}) <> Nil{}:
      do IO<Compile.ResultOf(Analyzed)>:
        return atomic_body(sql, tree)
    case _:
      do IO<Compile.ResultOf(Analyzed)>:
        return Fail{(2, "Unexpected PostgreSQL SQL body format")}

def analysis_body(names: List<&2, String>, sql: String) -> IO(Compile.ResultOf(Analyzed)):
  do IO<Compile.ResultOf(Analyzed)>:
    checking : Result<&1, &1, U32 & String, Pg.Rows> <- Pg.query("set local check_function_bodies = off")
    use_rows(Analyzed, checking, _ =>
      do IO<Compile.ResultOf(Analyzed)>:
        definition : Result<&1, &1, U32 & String, Pg.Rows> <-
          Pg.query("create function pg_temp.bwf_typed_sql(" ++ String.join(names, ", ") ++
            ") returns setof record language sql begin atomic\n" ++ sql ++ "\n; end")
        use_rows(Analyzed, definition, _ =>
          do IO<Compile.ResultOf(Analyzed)>:
            path : Result<&1, &1, U32 & String, Pg.Rows> <- Pg.query("set local search_path = pg_catalog")
            use_rows(Analyzed, path, _ =>
              do IO<Compile.ResultOf(Analyzed)>:
                result : Result<&1, &1, U32 & String, Pg.Rows> <- Pg.query(
                  "select pg_get_function_sqlbody(oid), prosqlbody::text from pg_proc " ++
                  "where pronamespace = pg_my_temp_schema() and proname = 'bwf_typed_sql'")
                use_rows(Analyzed, result, analyzed))))

def rollback(result: Compile.ResultOf(Analyzed), ended: Result<&1, &1, U32 & String, Pg.Rows>) -> Compile.ResultOf(Analyzed):
  match ended:
    case Done{_}: result
    case Fail{failure}: Fail{failure}

def transaction(names: Result<&2, &2, String, List<&2, String>>, sql: String) -> IO(Compile.ResultOf(Analyzed)):
  match names:
    case Fail{message}:
      do IO<Compile.ResultOf(Analyzed)>:
        return Fail{(1, message)}
    case Done{types}:
      do IO<Compile.ResultOf(Analyzed)>:
        begun : Result<&1, &1, U32 & String, Pg.Rows> <- Pg.query("begin")
        use_rows(Analyzed, begun, _ =>
          do IO<Compile.ResultOf(Analyzed)>:
            result : Compile.ResultOf(Analyzed) <- analysis_body(types, sql)
            ended : Result<&1, &1, U32 & String, Pg.Rows> <- Pg.query("rollback")
            return rollback(result, ended))

def analyze_oids(types: List<&2, U32>, sql: String) -> IO(Compile.ResultOf(Analyzed)):
  match types:
    case Nil{}: transaction(Done{[]}, sql)
    case _:
      do IO<Compile.ResultOf(Analyzed)>:
        names : Result<&1, &1, U32 & String, Pg.Rows> <- Pg.query(
          "select pg_catalog.format_type(oid, null) from unnest(array[" ++
          String.join(oid_strings(types), ",") ++ "]::oid[]) with ordinality as p(oid, position) order by position")
        use_rows(Analyzed, names, rows => transaction(formatted(rows), sql))

def encode_keys(items: List<&2, Text.Field>) -> List<&2, Sigma<&2, &2, String, _ => Json.Json>>:
  match items:
    case Nil{}: []
    case Text.Field{index, cast} <> tail: (index, Json.Str{cast}) <> encode_keys(tail)

def encode_nullable(items: List<&2, Bool>) -> List<&2, Json.Json>:
  match items:
    case Nil{}: []
    case value <> tail: Json.Boolean{value} <> encode_nullable(tail)

def encode_facts(facts: Infer.Facts) -> Json.Json:
  Infer.Facts{mode, nullable, keys, command, _} = facts
  Json.Obj{[("cardinality", Json.Str{mode}), ("nullable", Json.Arr{encode_nullable(nullable)}),
    ("parameterKeys", Json.Obj{encode_keys(keys)}), ("command", Json.Str{command})]}

def infer(size: Result<&2, &2, String, U32>, tree: String) -> IO(Reply):
  match size:
    case Fail{message}:
      do IO<Reply>:
        return Fail{(1, message)}
    case Done{count}:
      do IO<Reply>:
        facts : Compile.ResultOf(Infer.Facts) <- Infer.infer(Tree.query(tree), U32.to_nat(count))
        Compile.proceed(Infer.Facts, Json.Json, facts, value => do IO<Reply>: return Done{encode_facts(value)})

def analysis_report(parsed: Analyzed, size: Maybe<&2, String>) -> IO(Reply):
  match parsed size:
    case Analyzed{statement, tree} None{}:
      do IO<Reply>:
        return Done{Json.Arr{[Json.Str{statement}, Json.Str{tree}]}}
    case Analyzed{statement, +tree} Some{count}:
      do IO<Reply>:
        report : Reply <- infer(Url.parse_u32(count), tree)
        Compile.proceed(Json.Json, Json.Json, report, facts =>
          do IO<Reply>: return Done{Json.Arr{[Json.Str{statement}, Json.Str{tree}, facts]}})

def analyze(version_ok: Bool, types: Result<&2, &2, String, List<&2, U32>>, sql: String, size: Maybe<&2, String>) -> IO(Reply):
  match version_ok types:
    case False{} _:
      do IO<Reply>:
        return Fail{(2, "TypedSQL builds require PostgreSQL 14 or later")}
    case True{} Fail{message}:
      do IO<Reply>:
        return Fail{(1, message)}
    case True{} Done{oids}:
      do IO<Reply>:
        parsed : Compile.ResultOf(Analyzed) <- analyze_oids(oids, sql)
        Compile.proceed(Analyzed, Json.Json, parsed, doc => analysis_report(doc, size))

type Shape is Data:
  Shape{mode: Emit.Mode, writes: Bool, affected: Bool, nullable: List<&2, Bool>, keys: List<&2, Text.Field>}

def mutation(+command: String) -> Bool:
  List.contains(~String, ~String.eq, ["2", "3", "4", "5"], command)

def change_projection(affected: Bool, fields: List<&2, Pg.Column>) -> List<&2, Pg.Column>:
  Text.choose(List<&2, Pg.Column>, affected, [Pg.Column{"affected", 20, 0, 0}], fields)

def BuildResult() -> Type:
  Compile.ResultOf(Emit.Code)

def finish_build(build: Lower.Build, sql: String, prepared: Pg.Description, shape: Shape) -> IO(BuildResult):
  Lower.Build{suffix, execution, _, hints, +record, +shared} = build
  (types, +fields) = prepared
  Shape{mode, writes, +affected, nullability, keys} = shape
  Compile.proceed(Maybe<&2, List<&2, U32>>, Emit.Code, Compile.order(record, fields), order =>
    do IO<BuildResult>:
      binds : Compile.ResultOf(List<&2, Encode.Parameter>) <- Compile.inputs(types, hints, 0, keys, shared)
      Compile.proceed(List<&2, Encode.Parameter>, Emit.Code, binds, args =>
        do IO<BuildResult>:
          results : Compile.ResultOf(List<&2, Decode.Column>) <- Compile.outputs(change_projection(affected, fields),
            Text.choose(List<&2, Bool>, affected, [False{}], nullability), Compile.conversions(record),Doc.get(shared,"bindings"))
          Compile.proceed(List<&2, Decode.Column>, Emit.Code, results, columns =>
            do IO<BuildResult>: return Done{Emit.emit(suffix, execution, writes, Text.choose(Emit.Mode, affected, Emit.One{}, mode),
              affected, sql, order, args, columns)})))

def canonical(same: Bool, build: Lower.Build, sql: String, +after: Pg.Description, facts: Infer.Facts) -> IO(BuildResult):
  match same:
    case False{}:
      do IO<BuildResult>:
        return Fail{(2, "Expanding the SQL changed its parameter or result contract")}
    case True{}:
      (_, fields) = after
      Infer.Facts{mode, nullable, keys, +command, modifying_cte} = facts
      finish_build(build, sql, after, Shape{Emit.parse_mode(mode), mutation(command) || modifying_cte,
        List.is_empty(&2, Pg.Column, fields) && mutation(command), nullable, keys})

def expanded(parsed: Analyzed, +build: Lower.Build, +before: Pg.Description) -> IO(BuildResult):
  Analyzed{+statement, tree} = parsed
  Lower.Build{_,_,_,hints,_,shared} = build
  (types, fields) = before
  +parsed_tree = Tree.query(tree)
  do IO<BuildResult>:
    inferred : Compile.ResultOf(Infer.Facts) <- Infer.infer_bound(+catalog => +query =>
      Maybe.or(&2, String, Writes.check(Writes.optional_parameters(hints, 1), catalog, query), Identity.check(catalog, query)),
      Doc.get(shared,"bindings"), parsed_tree, List.length(&2, Pg.Column, fields))
    Compile.proceed(Infer.Facts, Emit.Code, inferred, facts =>
      do IO<BuildResult>:
        second : Compile.ResultOf(Pg.Description) <- prepare(statement, types, True{})
        Compile.proceed(Pg.Description, Emit.Code, second,
          +shape => canonical(Compile.compatible(before, shape), build, statement, shape, facts)))

def analyze_build(constraints: Bool, old_version: Bool, +project: Lower.Build, +sql: String, +prepared: Pg.Description) -> IO(BuildResult):
  match constraints old_version:
    case True{} _: finish_build(project, sql, prepared, Shape{Emit.Many{}, False{}, False{}, [], []})
    case False{} True{}:
      do IO<BuildResult>:
        return Fail{(2, "TypedSQL builds require PostgreSQL 14 or later")}
    case False{} False{}:
      (+types, +columns) = prepared
      do IO<BuildResult>:
        checked : Compile.ResultOf(Unit) <- Compile.validate_types(List.append(&2, U32, types, Compile.column_oids(columns)))
        Compile.proceed(Unit, Emit.Code, checked, _ =>
          do IO<BuildResult>:
            normalized : Compile.ResultOf(Analyzed) <- analyze_oids(types, sql)
            Compile.proceed(Analyzed, Emit.Code, normalized, parsed => expanded(parsed, project, prepared)))

def match_arity(matches: Bool, constraints: Bool, old_version: Bool, build: Lower.Build, sql: String,
                prepared: Pg.Description) -> IO(BuildResult):
  match matches:
    case True{}: analyze_build(constraints, old_version, build, sql, prepared)
    case False{}:
      do IO<BuildResult>:
        return Fail{(2, "SQL interpolations must be used as separate PostgreSQL values")}

def described(+build: Lower.Build, sql: String, +prepared: Pg.Description, version: U32) -> IO(BuildResult):
  Lower.Build{_, _, constraints, hints, _, _} = build
  (types, _) = prepared
  match_arity(Nat.is_eq(List.length(&2, U32, types), List.length(&2, Compile.Hint, hints)), constraints,
    U32.is_lt(version, 140000), build, sql, prepared)

def compile_query(query: Lower.SourceQuery, version: U32) -> IO(BuildResult):
  Lower.SourceQuery{build, +sql} = query
  do IO<BuildResult>:
    info : Compile.ResultOf(Pg.Description) <- prepare(sql, [], True{})
    Compile.proceed(Pg.Description, Emit.Code, info, shape => described(build, sql, shape, version))

@unsafe
def lower_loop(step: Lower.Step, +ctx: Lower.Context, +version: U32) -> IO(Reply):
  match step:
    case Lower.Invalid{error}:
      do IO<Reply>:
        return Fail{(2,error)}
    case Lower.Finished{value}:
      do IO<Reply>:
        return Done{value}
    case Lower.Generate{+query,next,call,at,args}:
      do IO<Reply>:
        result : BuildResult <- Cache.lookup(ctx,query,version,_ => compile_query(query,version))
        lower_loop(continue_lower(result,ctx,next,call,at,args),ctx,version)

def continue_lower(result: BuildResult, +ctx: Lower.Context, state: Lower.State, call: Lower.Call,
                   at: String, args: List<&2,P.Parameter>) -> Lower.Step:
  match result:
    case Fail{(_,message)}: Lower.failed(ctx,message,at,args)
    case Done{code}: Lower.advance(ctx,Lower.insert(state,call,code))

def dispatch(request: Json.Json, version: U32) -> IO(Reply):
  match request:
    case Json.Arr{Json.Str{"exec"} <> Json.Str{sql} <> Nil{}}:
      do IO<Reply>:
        result : Result<&1, &1, U32 & String, Pg.Rows> <- Pg.query(sql)
        return query_reply(result)
    case Json.Arr{Json.Str{"describe"} <> Json.Str{sql} <> Json.Arr{types} <> Json.Boolean{origins} <> Nil{}}:
      describe(numbers(types), sql, origins)
    case Json.Arr{Json.Str{"prepared"} <> Json.Arr{values} <> Nil{}}: run_prepared(strings(values))
    case Json.Arr{Json.Str{"analyze"} <> Json.Str{sql} <> Json.Arr{types} <> Nil{}}:
      analyze(U32.is_ge(version, 140000), numbers(types), sql, None{})
    case Json.Arr{Json.Str{"analysis"} <> Json.Str{sql} <> Json.Arr{types} <> Json.Number{size} <> Nil{}}:
      analyze(U32.is_ge(version, 140000), numbers(types), sql, Some{size})
    case Json.Arr{Json.Str{"infer"} <> Json.Str{tree} <> Json.Number{size} <> Nil{}}:
      infer(Url.parse_u32(size), tree)
    case Json.Arr{Json.Str{"models"} <> Nil{}}: Models.generate(Json.Null{})
    case Json.Arr{Json.Str{"models"} <> bindings <> Nil{}}: Models.generate(bindings)
    case Json.Arr{Json.Str{"models"} <> bindings <> Json.Arr{types} <> Nil{}}: Models.shared(bindings,types)
    case Json.Arr{Json.Str{"schema"} <> Nil{}}: Models.schema()
    case Json.Arr{Json.Str{"stage"} <> input <> Nil{}}: Stage.stage(input, ctx => step => lower_loop(step, ctx, version))
    case Json.Arr{Json.Str{"lower"} <> +input <> Nil{}}:
      +ctx = Lower.context(input)
      lower_loop(Lower.start(ctx,input),ctx,version)
    case _:
      do IO<Reply>:
        return invalid()

def read_request(parsed: Result<&2, &2, String, Json.Json>, version: U32) -> IO(Reply):
  match parsed:
    case Fail{message}:
      do IO<Reply>:
        return Fail{(1, message)}
    case Done{request}: dispatch(request, version)

def next_line(input: File & Result<&1, &1, U32 & String, String>,
              process: String -> File -> IO(Unit)) -> IO(Unit):
  match input:
    case (file, Fail{(code, message)}):
      do IO<Unit>:
        File.close(file)
        IO.die(Unit, code, message)
    case (file, Done{SNil{}}): File.close(file)
    case (file, Done{line}): process(line, file)

@unsafe
def serve(file: File, +version: U32) -> IO(Unit):
  do IO<Unit>:
    input : File & Result<&1, &1, U32 & String, String> <- File.read_line(file, 67108864)
    next_line(input, line => source =>
      do IO<Unit>:
        answer : Reply <- read_request(Json.parse(line), version)
        JsonIO.write(reply(answer))
        serve(source, version))

def start(result: Result<&1, &1, U32 & String, U32>) -> IO(Unit):
  match result:
    case Fail{failure}: JsonIO.write(reply(Fail{failure}))
    case Done{+version}:
      do IO<Unit>:
        _ : Pg.Rows <- IO.try(Pg.Rows, Pg.query("set statement_timeout = '10s'"))
        file : File <- IO.try(File, File.open("/dev/stdin", "r"))
        JsonIO.write(success(Json.Null{}))
        serve(file, version)

def main() -> IO(Unit):
  do IO<Unit>:
    result : Result<&1, &1, U32 & String, U32> <- Pg.open_connection()
    start(result)
