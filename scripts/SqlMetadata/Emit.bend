import Base
import ./Decode.bend as Decode
import ./Encode.bend as Encode
import ./Codecs.bend as Codecs
import ../../libs/http/Text.bend as Text

type Mode is Data:
  One{}
  Optional{}
  Many{}

type Execution is Data:
  Application{}
  Database{}
  Session{}
  Statement{}

def parse_mode(+text: String) -> Mode:
  Text.choose(Mode, String.eq(text, "one"), One{},
    Text.choose(Mode, String.eq(text, "optional"), Optional{}, Many{}))

def in_session(execution: Execution) -> Bool:
  match execution:
    case Session{}: True{}
    case _: False{}

type Selection is Data:
  Selection{row: String, type_parameter: String, parameters: String, arguments: String, decoded: String}

def row_kind(layout: Selection) -> String:
  match layout:
    case Selection{row, _, _, _, _}: row

def nested_pair(values: List<&2, String>) -> String:
  match values:
    case Nil{}: ""
    case value <> Nil{}: value
    case value <> tail: "(" ++ value ++ ", " ++ nested_pair(tail) ++ ")"

def nested_kind(kinds: List<&2, String>) -> String:
  match kinds:
    case Nil{}: "Unit"
    case kind <> Nil{}: kind
    case kind <> tail: "Sql.Pair(" ++ kind ++ ", " ++ nested_kind(tail) ++ ")"

def pick(order: List<&2, U32>, +items: List<&2, String>) -> List<&2, String>:
  match order:
    case Nil{}: []
    case n <> tail: Text.value_or(List.get(&2, String, items, U32.to_nat(n)), "") <> pick(tail, items)

def make_row(kind: String, fields: String) -> Selection:
  Selection{"Record", "~Record: Data", "~Record: Data, ~make_row: " ++ kind ++ " -> " ++ Decode.outcome("Record") ++ ", ",
    "~Record, ~make_row, ", "make_row(" ++ fields ++ ")"}

def select_row(order: Maybe<&2, List<&2, U32>>, kinds: List<&2, String>, values: List<&2, String>) -> Selection:
  match order:
    case None{}: Selection{nested_kind(kinds), "", "", "", "return " ++ nested_pair(values)}
    case Some{+indices}:
      make_row(String.join(pick(indices, kinds), " -> "), String.join(pick(indices, values), ", "))

def row_value(fields: Bool, mode: Mode, row: String) -> String:
  match fields mode:
    case False{} _: "Unit"
    case True{} One{}: row
    case True{} Optional{}: "Maybe<&2, " ++ row ++ ">"
    case True{} _: "List<&2, " ++ row ++ ">"

def result_declaration(execution: Execution, +suffix: String, type_parameter: String, +value: String) -> String:
  match execution:
    case Statement{}: ""
    case _:
      "def result_" ++ suffix ++ "(" ++ type_parameter ++ ") -> Data:\n  " ++
      Text.choose(String, in_session(execution), value, Decode.outcome(value)) ++ "\n\n"

def decode_row(cells: List<&2, String>, +suffix: String, +row: String, parameters: String,
                checks: List<&2, String>, decoded: String) -> String:
  match cells:
    case Nil{}: ""
    case _:
      +result = Decode.outcome(row)
      "def decode_" ++ suffix ++ "(" ++ parameters ++ "row: Sql.Row) -> " ++ result ++ ":\n" ++
      "  match row:\n    case [" ++ String.join(cells, ", ") ++ "]:\n      do " ++ result ++ ":\n" ++
      String.join(checks, "") ++ "        " ++ decoded ++ "\n" ++
      "    case _: Fail{\"SQL row shape mismatch\"}\n\n"

def collect(fields: Bool, mode: Mode, +suffix: String, +row: String, parameters: String,
            +arguments: String, value: String, +result: String) -> String:
  match fields mode:
    case True{} Many{}:
      "def collect_" ++ suffix ++ "(" ++ parameters ++ "rows: Sql.Rows, acc: " ++ value ++ ") -> " ++ result ++ ":\n" ++
      "  match rows:\n    case Nil{}: Done{List.reverse(&2, " ++ row ++ ", acc)}\n" ++
      "    case head <> tail:\n      do " ++ result ++ ":\n" ++
      "        item : " ++ row ++ " <- decode_" ++ suffix ++ "(" ++ arguments ++ "head)\n" ++
      "        collect_" ++ suffix ++ "(" ++ arguments ++ "tail, item <> acc)\n\n"
    case _ _: ""

def row_body(fields: Bool, mode: Mode, suffix: String, row: String, arguments: String, result: String) -> String:
  match fields mode:
    case False{} _: "  Done{Unit{}}\n"
    case True{} Many{}: "  collect_" ++ suffix ++ "(" ++ arguments ++ "rows, [])\n"
    case True{} Optional{}:
      "  match rows:\n    case Nil{}: Done{None{}}\n    case row <> Nil{}:\n      do " ++ result ++ ":\n" ++
      "        value : " ++ row ++ " <- decode_" ++ suffix ++ "(" ++ arguments ++ "row)\n        return Some{value}\n" ++
      "    case _: Fail{\"SQL row count mismatch\"}\n"
    case True{} _:
      "  match rows:\n    case row <> Nil{}: decode_" ++ suffix ++ "(" ++ arguments ++ "row)\n" ++
      "    case _: Fail{\"SQL row count mismatch\"}\n"

def cardinality(affected: Bool, mode: Mode) -> String:
  match affected mode:
    case True{} _: "Pg.Affected{}"
    case False{} One{}: "Pg.One{}"
    case False{} Optional{}: "Pg.Optional{}"
    case False{} _: "Pg.Many{}"

def contract(named: Bool, +fields: String, types: List<&2, String>) -> String:
  match named:
    case True{}: "Pg.NamedContract{" ++ fields ++ ", [" ++ String.join(types, ", ") ++ "]}"
    case False{}: "Pg.Contract{" ++ fields ++ "}"

def expected(oids: List<&2, String>, columns: List<&2, String>, shape: String,
             types: List<&2, String>, named: Bool) -> String:
  contract(named, "[" ++ String.join(oids, ", ") ++ "], [" ++ String.join(columns, ", ") ++ "], " ++ shape, types)

def statement_args(+parameters: String, args: List<&2, String>) -> String:
  match args:
    case Nil{}: String.take(parameters, Nat.sub(String.length(parameters), 2n))
    case _: parameters ++ String.join(args, ", ")

def database(+application: Bool, +suffix: String, +parameters: String, +arguments: String, +result: String, +args: List<&2, String>,
             values: String, statement: String, reads: String, shape: String) -> String:
  signature = statement_args(parameters, Text.choose(List<&2, String>, application, args, "database: String" <> args))
  callee = Text.choose(String, application, "Sql.application_query(", "Sql.observed_query(database, ")
  "\ndef outcome_" ++ suffix ++ "(" ++ parameters ++ "result: Sql.Outcome(Sql.Rows)) -> " ++ result ++ ":\n" ++
  "  match result:\n    case Fail{error}: Fail{error}\n    case Done{rows}: rows_" ++ suffix ++ "(" ++ arguments ++ "rows)\n\n" ++
  "def query_" ++ suffix ++ "(" ++ signature ++ ") -> IO(" ++ result ++ "):\n" ++
  "  do IO<" ++ result ++ ">:\n" ++
  "    result : Sql.Outcome(Sql.Rows) <- " ++ callee ++ statement ++ ",\n" ++
  " [" ++ values ++ "], " ++ reads ++ ", Some{" ++ shape ++ "})\n    return outcome_" ++ suffix ++ "(" ++ arguments ++ "result)\n"

def row_callback(+suffix: String, arguments: String) -> String:
  match arguments:
    case SNil{}: "rows_" ++ suffix
    case _: "rows => rows_" ++ suffix ++ "(" ++ arguments ++ "rows)"

def statement(+session: Bool, +suffix: String, parameters: String, arguments: String, +value: String,
              args: List<&2, String>, values: String, sql: String, reads: String, shape: String) -> String:
  +request = "Sql.Statement{Pg.Request{Pg.Observed{" ++ sql ++ ", [" ++ values ++ "], " ++ reads ++ "}, Some{" ++ shape ++ "}}, " ++
    row_callback(suffix, arguments) ++ "}"
  "\ndef query_" ++ suffix ++ "(" ++ statement_args(parameters, args) ++ ") -> Sql." ++
  Text.choose(String, session, "Session", "Statement") ++ "<" ++ value ++ ">:\n  " ++
  Text.choose(String, session, "Sql.execute(" ++ value ++ ", " ++ request ++ ")", request) ++ "\n"

def action(+execution: Execution, suffix: String, parameters: String, arguments: String,
           value: String, result: String, args: List<&2, String>, values: String, sql: String, reads: String, shape: String) -> String:
  match execution:
    case Application{}: database(True{}, suffix, parameters, arguments, result, args, values, sql, reads, shape)
    case Database{}: database(False{}, suffix, parameters, arguments, result, args, values, sql, reads, shape)
    case _: statement(in_session(execution), suffix, parameters, arguments, value, args, values, sql, reads, shape)

type Code is Data:
  Code{source: String, kind: String}

def quote_reads(reads: List<&2, String>) -> List<&2, String>:
  match reads:
    case Nil{}: []
    case table <> rest: Codecs.literal(table) <> quote_reads(rest)

def generated(+suffix: String, +execution: Execution, +mode: Mode, affected: Bool, sql: String, reads: List<&2, String>, +value: String,
              layout: Selection, call: Encode.Arguments, columns: Decode.Columns) -> Code:
  Selection{+row, type_parameter, +parameters, +arguments, decoded} = layout
  Encode.Arguments{oids, args, values, types, named, encoders} = call
  Decode.Columns{kinds, checks, _, +cells, descriptions, decoders} = columns
  +result = Decode.outcome(value)
  +fields = Bool.not(List.is_empty(&2, String, kinds))
  shape = expected(oids, descriptions, cardinality(affected, mode), types, named)
  source = encoders ++ decoders ++ result_declaration(execution, suffix, type_parameter, value) ++
    decode_row(cells, suffix, row, parameters, checks, decoded) ++
    collect(fields, mode, suffix, row, parameters, arguments, value, result) ++
    "def rows_" ++ suffix ++ "(" ++ parameters ++ "rows: Sql.Rows) -> " ++ result ++ ":\n" ++
    row_body(fields, mode, suffix, row, arguments, result) ++
    action(execution, suffix, parameters, arguments, value, result, args, String.join(values, ", "), Codecs.literal(sql), "[" ++ String.join(quote_reads(reads), ", ") ++ "]", shape)
  Code{source,value}

def emit_columns(suffix: String, execution: Execution, +mode: Mode, affected: Bool, sql: String, reads: List<&2, String>,
                 order: Maybe<&2, List<&2, U32>>, call: Encode.Arguments, +columns: Decode.Columns) -> Code:
  Decode.Columns{+kinds, _, values, _, _, _} = columns
  +layout = select_row(order, kinds, values)
  generated(suffix, execution, mode, affected, sql, reads,
    row_value(Bool.not(List.is_empty(&2, String, kinds)), mode, row_kind(layout)),
    layout, call, columns)

def emit(+suffix: String, execution: Execution, mode: Mode, +affected: Bool, sql: String, reads: List<&2, String>,
         order: Maybe<&2, List<&2, U32>>, parameters: List<&2, Encode.Parameter>,
         columns: List<&2, Decode.Column>) -> Code:
  emit_columns(suffix, execution, mode, affected, sql, reads, order, Encode.encode(parameters, suffix, 0),
    Decode.columns(columns, suffix, 0, Bool.not(affected)))
