"""Compile controller SQL blocks using PostgreSQL's description and Bend's checker."""
from __future__ import annotations

from collections import Counter
from dataclasses import dataclass
from hashlib import sha256
import os
import re

from sql_analysis import Node, infer, query_tree
from sql_types import Catalog, array_hint, hints, nullable_elements, nullable_hint, quote


BEND_TOKEN = re.compile(r'''(?:sql[ \t]*\(|(?:sql|statement)\b(?=[ \t]+(?:"""|as\b)))|[a-zA-Z_][\w.]*|"([^"\\]|\\.)*"|'([^'\\]|\\.)*'|#\{|#[^\n]*|[{}()]''')
BIND = re.compile(r'([ \t]+)\+?([a-zA-Z_][a-zA-Z_0-9]*)[ \t]+<-[ \t]*')
RECORD = re.compile(r'[ \t]+as[ \t]+([A-Za-z_][\w.]*)')
SQL_OPEN = re.compile(r'[ \t]+"""')
SQL_TOKEN = re.compile(r'''\$\{|"""|--[^\n]*|/\*|\$(?:[^\W\d]\w*)?\$|\$[0-9]+|[eE]'|['"]|[^\W\d][\w$]*|\s+|.''')
CONTEXT_DATABASE = {'Context': 'context_database', 'Config': 'database', 'SignedIn': 'signed_in_database'}


@dataclass
class Query:
    start: int
    end: int
    sql: str
    args: list
    database: str | None
    tokens: list
    binding: str | None
    record: str | None


def location(path, source, offset):
    line = source.count('\n', 0, offset) + 1
    column = offset - source.rfind('\n', 0, offset)
    return f'{path}:{line}:{column}'


def comment_end(source, start, opening, closing):
    tokens = re.compile(re.escape(opening) + '|' + re.escape(closing))
    depth = 1
    for match in tokens.finditer(source, start + len(opening)):
        depth += 1 if match[0] == opening else -1
        if depth == 0:
            return match.end()
    return len(source)


def bend_end(source, start, opening, closing, fail):
    depth = 1
    pos = start
    while match := BEND_TOKEN.search(source, pos):
        token = match[0]
        pos = match.end()
        if token == '#{':
            pos = comment_end(source, match.start(), '#{', '#}')
        elif token == opening:
            depth += 1
        elif token == closing:
            depth -= 1
            if depth == 0:
                return match.start()
    fail(start, f'Expected {closing} to close the Bend expression in SQL')


def sql_string_end(source, pos, quote_char, escaped, fail):
    while pos < len(source):
        if escaped and source[pos] == '\\':
            pos += 2
        elif source[pos:pos + 2] == quote_char * 2:
            pos += 2
        elif source[pos] == quote_char:
            return pos + 1
        else:
            pos += 1
    fail(pos, 'Unterminated PostgreSQL string or identifier in SQL block')


def read_sql(source, pos, fail):
    sql, args = [], []
    while pos < len(source):
        match = SQL_TOKEN.match(source, pos)
        token = match[0]
        start = pos
        pos = match.end()
        if token == '"""':
            return pos, sql, args
        if token == '${':
            end = bend_end(source, pos, '{', '}', fail)
            expression = source[pos:end].strip()
            if not expression:
                fail(start, 'Expected a Bend expression in the SQL parameter')
            args.append((expression, start))
            pos = end + 1
            token = f'${len(args)}'
            sql.append(token)
            continue
        if token.startswith('$') and len(token) > 1:
            if token[1:2].isdigit():
                fail(start, 'Use a Bend interpolation instead of a positional SQL parameter')
            end = source.find(token, pos)
            if end < 0:
                fail(start, f'Unterminated PostgreSQL dollar quote {token}')
            pos = end + len(token)
        elif token == '/*':
            pos = comment_end(source, start, '/*', '*/')
        elif token[-1:] in ("'", '"'):
            pos = sql_string_end(source, pos, token[-1], len(token) == 2, fail)
        sql.append(source[start:pos])
    fail(pos, 'Unterminated SQL block')


def queries(path, source):
    def fail(pos, message):
        raise ValueError(f'{location(path, source, pos)}: {message}')

    pos = 0
    while match := BEND_TOKEN.search(source, pos):
        token = match[0]
        pos = match.end()
        if token == '#{':
            pos = comment_end(source, match.start(), '#{', '#}')
        if token not in ('sql', 'statement') and not (token.startswith('sql') and token.endswith('(')):
            continue
        beginning = source.rfind('\n', 0, match.start()) + 1
        binding = BIND.fullmatch(source[beginning:match.start()])
        database = None
        if token.endswith('('):
            if not binding:
                continue
            end = bend_end(source, pos, '(', ')', fail)
            database = source[pos:end].strip()
            pos = end + 1
        elif token == 'statement':
            binding = None
        record = RECORD.match(source, pos)
        delimiter = SQL_OPEN.match(source, record.end() if record else pos)
        if not delimiter:
            if record or re.match(r'[ \t]+as\b', source[pos:]):
                fail(match.start(), 'Expected as RecordName followed by a triple-quoted SQL block')
            continue
        if database == '':
            fail(match.start(), 'Expected a database expression in sql(…)')
        if token != 'statement' and not binding:
            fail(match.start(), 'Use an SQL block as a do binding: result <- sql """…"""')
        pos, tokens, args = read_sql(source, delimiter.end(), fail)
        yield Query(match.start(), pos, ''.join(tokens), args, database, tokens,
                    binding[2] if binding else None, record[1] if record else None)


def field_type(kind, nullable):
    return f'Maybe<&2, {kind}>' if nullable else kind


def pair(values):
    if len(values) == 1:
        return values[0]
    return '(' + values[0] + ', ' + pair(values[1:]) + ')'


def in_arrays(query, shapes):
    tokens = query.tokens.copy()
    meaningful = [(index, token) for index, token in enumerate(tokens)
                  if token.strip() and not token.startswith(('--', '/*'))]
    for index in range(len(meaningful) - 1, 1, -1):
        if index + 1 >= len(meaningful):
            continue
        (before, keyword), (_, left), (_, parameter), (after, right) = meaningful[index - 2:index + 2]
        if keyword.lower() != 'in' or left != '(' or right != ')' or not re.fullmatch(r'\$\d+', parameter):
            continue
        if not array_hint(shapes[int(parameter[1:]) - 1]):
            continue
        negative = index >= 3 and meaningful[index - 3][1].lower() == 'not'
        if negative:
            before = meaningful[index - 3][0]
        tokens[before:after + 1] = [f'{"<> ALL" if negative else "= ANY"}({parameter})']
    return ''.join(tokens)


def scalar_encoder(name, codec, lines):
    if codec.kind == 'Json.Json':
        # Encoding JSON may fail. The parameter uses PostgreSQL's validated text form.
        kind = 'Sql.JsonText'
        body = ['  Sql.JsonText{value} = parameter', '  value']
    elif codec.constructor:
        kind = codec.kind
        body = [f'  Sql.{codec.constructor}{{value}} = parameter',
                '  "\\\\x" ++ value' if codec.constructor == 'Bytes' else '  value']
    elif codec.kind == 'Bool':
        kind = codec.kind
        body = ['  Text.choose(String, parameter, "t", "f")']
    else:
        kind = codec.kind
        body = ['  parameter']
    lines.extend([f'def {name}(parameter: {kind}) -> String:', *body, ''])
    return kind


def encode_parameter(codec, shape, name, encoder, lines):
    item = scalar_encoder(encoder, codec.element or codec, lines)
    kind = item
    if codec.element:
        nullable_items = nullable_elements(shape)
        kind = f'List<&2, {field_type(item, nullable_items)}>'
        array_encoder = encoder + '_array'
        array_cells = encoder + '_cells'
        lines.extend([f'def {array_cells}(items: {kind}) -> List<&2, Maybe<&2, String>>:',
                      '  match items:', '    case Nil{}: []'])
        if nullable_items:
            lines.extend([f'    case None{{}} <> rest: None{{}} <> {array_cells}(rest)',
                          f'    case Some{{value}} <> rest: Some{{{encoder}(value)}} <> {array_cells}(rest)'])
        else:
            lines.append(f'    case value <> rest: Some{{{encoder}(value)}} <> {array_cells}(rest)')
        lines.extend(['', f'def {array_encoder}(items: {kind}) -> String:',
                      f'  "{{" ++ Sql.array_join({array_cells}(items)) ++ "}}"', ''])
        encoder = array_encoder
    if nullable_hint(shape):
        optional = encoder + '_optional'
        kind = field_type(kind, True)
        lines.extend([f'def {optional}(value: {kind}) -> Maybe<&2, String>:',
                      '  match value:', '    case None{}: None{}',
                      f'    case Some{{item}}: Some{{{encoder}(item)}}', ''])
        return kind, f'{optional}({name})'
    return kind, f'Some{{{encoder}({name})}}'


def field_decoder(codec, name, lines):
    result = f'Result<&2, &2, String, {codec.kind}>'
    if codec.element:
        item = field_decoder(codec.element, name + '_element', lines)
        scan = name + '_array'
        lines.extend([f'def {scan}(items: List<&2, Json.Json>) -> {result}:',
                      '  match items:', '    case Nil{}: Done{[]}',
                      f'    case Json.Null{{}} <> tail:', f'      do {result}:',
                      f'        rest : {codec.kind} <- {scan}(tail)', '        return None{} <> rest',
                      f'    case Json.Str{{text}} <> tail:', f'      do {result}:',
                      f'        value : {codec.element.kind} <- {item}(Some{{text}})',
                      f'        rest : {codec.kind} <- {scan}(tail)', '        return Some{value} <> rest',
                      '    case _: Fail{"Invalid PostgreSQL array element"}', '',
                      f'def {name}(cell: Maybe<&2, String>) -> {result}:', f'  do {result}:',
                      '    json : Json.Json <- Sql.json_cell(cell)',
                      '    items : List<&2, Json.Json> <- Sql.array_items(json)',
                      f'    {scan}(items)', ''])
    else:
        lines.extend([f'def {name}(cell: Maybe<&2, String>) -> {result}:',
                      '  ' + codec.decode.replace('CELL', 'cell'), ''])
    return name


SET_CONSTRAINTS = re.compile(r'\s*set\s+constraints\s+all\s+(?:deferred|immediate)\s*;?\s*', re.I)


def record_column_order(record, fields, columns):
    if not columns:
        raise ValueError(f'SQL record {record} requires a statement that returns columns')
    names = [column[0] for column in columns]
    duplicates = [name for name, count in Counter(names).items() if count > 1]
    if duplicates:
        raise ValueError(f'SQL record {record} has duplicate result labels: {", ".join(duplicates)}. Use SQL aliases.')
    missing = [field for field in fields if field not in names]
    extra = [name for name in names if name not in fields]
    if missing or extra:
        differences = []
        if missing:
            differences.append('missing columns: ' + ', '.join(missing))
        if extra:
            differences.append('unexpected columns: ' + ', '.join(extra))
        raise ValueError(f'SQL record {record} does not match the SQL projection ({"; ".join(differences)})')
    indices = {name: index for index, name in enumerate(names)}
    return [indices[field] for field in fields]


def read_tables(db, tree):
    """Follow resolved relations inside joins, sublinks, and CTEs, even for empty results."""
    oids = set()
    functions = set()
    stack = [tree]
    while stack:
        node = stack.pop()
        if isinstance(node, Node):
            if node.kind == 'RANGETBLENTRY' and node.get('rtekind') == '0':
                oids.add(int(node.get('relid')))
            for field in ('funcid', 'aggfnoid', 'winfnoid', 'opfuncid'):
                if node.get(field) and node.get(field) != '0':
                    functions.add(int(node.get(field)))
            stack.extend(node.fields.values())
        elif isinstance(node, tuple):
            stack.extend(node)
    # A user-defined SQL function may perform reads absent from its calling query tree.
    if functions and db.execute("select 1 from pg_catalog.pg_proc where pronamespace <> 'pg_catalog'::regnamespace"
                                " and oid in (" + ','.join(map(str, sorted(functions))) + ") limit 1"):
        return ['*']
    if not oids:
        return []
    rows = db.execute("select relname, relkind, relhassubclass, relrowsecurity from pg_catalog.pg_class where oid in ("
                      + ','.join(map(str, sorted(oids))) + ") order by relname")
    # Views, inherited scans and row-security policies can read additional tables at runtime.
    if any(kind != 'r' or inherited == 't' or policies == 't' for _, kind, inherited, policies in rows):
        return ['*']
    return sorted({row[0] for row in rows})


def generate_query(query, number, db, shapes, execution, record_fields=None):
    sql = in_arrays(query, shapes)
    params, columns = db.describe(sql, origins=True)
    if len(params) != len(query.args):
        raise ValueError('SQL interpolations must be used as separate PostgreSQL values')
    reads = ["*"]
    catalog = Catalog(db)
    if SET_CONSTRAINTS.fullmatch(sql):
        statement, affected, keys, mode, nullable = sql, False, {}, 'many', []
    else:
        # Unsupported types are reported against the source query before lowering.
        for oid in (*params, *(col[1] for col in columns)):
            catalog.codec(oid)
        statement, tree = db.analyze(sql, params)
        canonical_params, canonical_columns = db.describe(statement, origins=True, parameter_oids=params)
        if (canonical_params != params or len(canonical_columns) != len(columns)
                or any(before[1:] != after[1:] or before[0] not in ('?column?', after[0])
                       for before, after in zip(columns, canonical_columns))):
            raise ValueError('Expanding the SQL changed its parameter or result contract')
        columns = canonical_columns
        mode, nullable = infer(db, tree, len(columns))
        parsed = query_tree(tree)
        command_type = parsed.get('commandType')
        affected = not columns and command_type in ('2', '3', '4', '5')
        keys = catalog.parameter_keys(tree)
        if command_type == '1':
            reads = read_tables(db, parsed)
    suffix = str(number)
    run = f'query_{suffix}'
    source_columns = columns
    order = record_column_order(query.record, record_fields, source_columns) if record_fields is not None else None
    if affected:
        columns, nullable, mode = [('affected', 20, 0, 0)], [False], 'one'
    lines, values, fields, parameter_types, decoders, codecs = [], [], [], [], [], []
    args = []
    for i, (oid, shape) in enumerate(zip(params, shapes)):
        name = f'p{i}'
        nominal = keys.get(i)
        if 'Id<' not in shape and shape:
            nominal = None
        codec = catalog.codec(oid, nominal)
        kind, value = encode_parameter(codec, shape, name, f'encode_{suffix}_{i}', lines)
        args.append(f'{name}: {kind}')
        values.append(value)
        parameter_types.append(f'Some{{{quote(codec.type_name)}}}' if codec.type_name else 'None{}')
    for i, ((_, oid, table, column), is_nullable) in enumerate(zip(columns, nullable)):
        codec = catalog.codec(oid, catalog.key(table, column) if oid == 2950 else None)
        codecs.append(codec)
        decoder = field_decoder(codec, f'cell_{suffix}_{i}', lines)
        field = field_type(codec.kind, is_nullable)
        if is_nullable:
            optional = decoder + '_optional'
            optional_result = f'Result<&2, &2, String, {field}>'
            lines.extend([f'def {optional}(cell: Maybe<&2, String>) -> {optional_result}:',
                          '  match cell:', '    case None{}: Done{None{}}', '    case Some{x}:',
                          f'      do {optional_result}:',
                          f'        value : {codec.kind} <- {decoder}(Some{{x}})',
                          '        return Some{value}', ''])
            decoder = optional
        decoders.append(f'{decoder}(c{i})')
        fields.append(field)
    type_parameter, row_parameters, row_arguments = '', '', ''
    decoded_values = [f'v{i}' for i in range(len(fields))]
    if order is not None:
        row = 'Record'
        type_parameter = '~Record: Data'
        constructor_type = ' -> '.join([*(fields[i] for i in order), row])
        row_parameters = f'{type_parameter}, ~make_row: {constructor_type}, '
        row_arguments = '~Record, ~make_row, '
        decoded = 'make_row(' + ', '.join(decoded_values[i] for i in order) + ')'
    else:
        row = fields[-1] if fields else 'Unit'
        for field in reversed(fields[:-1]):
            row = f'Sql.Pair({field}, {row})'
        decoded = pair(decoded_values) if fields else ''
    value = row if mode == 'one' else f'Maybe<&2, {row}>' if mode == 'optional' else f'List<&2, {row}>'
    if not fields:
        value = 'Unit'
    result = f'Result<&2, &2, String, {value}>'
    if execution != 'statement':
        lines += [f'def result_{suffix}({type_parameter}) -> Data:', f'  {value if execution == "session" else result}', '']
    if fields:
        cells = ', '.join(f'c{i}' for i in range(len(fields)))
        lines += [f'def decode_{suffix}({row_parameters}row: Sql.Row) -> Result<&2, &2, String, {row}>:',
                  '  match row:', f'    case [{cells}]:', f'      do Result<&2, &2, String, {row}>:']
        for i, (kind, decoder) in enumerate(zip(fields, decoders)):
            lines.append(f'        v{i} : {kind} <- {decoder}')
        lines += ['        return ' + decoded,
                  '    case _: Fail{"SQL row shape mismatch"}', '']
    lines += [f'def rows_{suffix}({row_parameters}rows: Sql.Rows) -> {result}:']
    if not fields:
        lines += ['  Done{Unit{}}']
    elif mode == 'many':
        lines += ['  match rows:', '    case Nil{}: Done{[]}', '    case head <> tail:',
                  f'      do {result}:',
                  f'        value : {row} <- decode_{suffix}({row_arguments}head)',
                  f'        rest : {value} <- rows_{suffix}({row_arguments}tail)',
                  '        return value <> rest']
    else:
        lines += ['  match rows:']
        if mode == 'optional':
            lines += ['    case Nil{}: Done{None{}}',
                      '    case row <> Nil{}:', f'      do {result}:',
                      f'        value : {row} <- decode_{suffix}({row_arguments}row)', '        return Some{value}']
        else:
            lines += [f'    case row <> Nil{{}}: decode_{suffix}({row_arguments}row)']
        lines += ['    case _: Fail{"SQL row count mismatch"}']
    expected = []
    for (name, oid, _, _), allows_null, codec in zip(source_columns, nullable, codecs):
        constructor = ('Named' if codec.type_name else '') + ('Array' if codec.element else '') + 'Column'
        descriptor = quote(codec.type_name) if codec.type_name else str(oid)
        expected.append(f'Pg.{constructor}{{{quote(name)}, {descriptor}, {"True{}" if allows_null else "False{}"}}}')
    parameter_oids = ', '.join(map(str, params))
    cardinality = 'Pg.Affected{}' if affected else {'one':'Pg.One{}', 'optional':'Pg.Optional{}', 'many':'Pg.Many{}'}[mode]
    if any(name != 'None{}' for name in parameter_types):
        contract = f'Pg.NamedContract{{[{parameter_oids}], [{", ".join(expected)}], {cardinality}, [{", ".join(parameter_types)}]}}'
    else:
        contract = f'Pg.Contract{{[{parameter_oids}], [{", ".join(expected)}], {cardinality}}}'
    parameters = ', '.join(values)
    tables = '[' + ', '.join(map(quote, reads)) + ']'
    if execution == 'database':
        lines += ['', f'def outcome_{suffix}({row_parameters}result: Sql.Outcome(Sql.Rows)) -> {result}:',
                  '  match result:', '    case Fail{error}: Fail{error}',
                  f'    case Done{{rows}}: rows_{suffix}({row_arguments}rows)', '',
                  f'def {run}({row_parameters}{", ".join(["database: String", *args])}) -> IO({result}):',
                  f'  do IO<{result}>:',
                  f'    result : Sql.Outcome(Sql.Rows) <- Sql.observed_query(database, {quote(statement)},',
                  f' [{parameters}], {tables}, Some{{{contract}}})',
                  f'    return outcome_{suffix}({row_arguments}result)', '']
    else:
        decode = f'rows => rows_{suffix}({row_arguments}rows)' if row_arguments else f'rows_{suffix}'
        descriptor = f'Sql.Statement{{Pg.Request{{Pg.Observed{{{quote(statement)}, [{parameters}], {tables}}}, Some{{{contract}}}}}, {decode}}}'
        session = execution == 'session'
        kind = 'Session' if session else 'Statement'
        body = f'Sql.execute({value}, {descriptor})' if session else descriptor
        signature = (row_parameters + ', '.join(args)).removesuffix(', ')
        lines += ['', f'def {run}({signature}) -> Sql.{kind}<{value}>:', f'  {body}', '']
    return lines, value


def session_scope(source, line_start, query_start, imports, sql_lib):
    indent = len(source[line_start:query_start]) - len(source[line_start:query_start].lstrip())
    offset = line_start
    for line in reversed(source[:line_start].splitlines(keepends=True)):
        offset -= len(line)
        if not line.strip() or len(line) - len(line.lstrip()) >= indent:
            continue
        if line.startswith(('def ', '@unsafe def ')):
            break
        if monad := re.search(r'(?:^|[ =])do[ \t]+([\w.]+)[ \t]*<', line):
            alias, _, name = monad[1].partition('.')
            return offset if name == 'Session' and imports.get(alias) == sql_lib else None
    return None


def lower(path, target, source, syntax, blocks, definitions, imports, controller, db, sql_lib, sql_source, lookup_record):
    name = 'BwfSql_' + sha256(str(path).encode()).hexdigest()[:12]
    generated = target.with_name(name + '.bend')
    code = ['import Base']
    libs = sql_lib.parent.parent
    for module, alias in ((sql_lib, 'Sql'), (libs / 'http/Text.bend', 'Text'),
                          (libs / 'postgres_runtime/Postgres.bend', 'Pg'), (libs / 'json/Json.bend', 'Json')):
        relative = os.path.relpath(module, target.parent)
        if not relative.startswith('.'):
            relative = './' + relative
        code.append(f'import {relative} as {alias}')
    output = [f'import ./{generated.name} as {name}\n']
    previous = 0
    positions, inferred = {}, {}
    for number, query in enumerate(blocks, 1):
        where = location(path, source, query.start)
        database = query.database
        _, end, _, _, scope = next((definition for definition in reversed(definitions) if definition[0] < query.start), (0, 0, '', None, {}))
        line = source.rfind('\n', 0, query.start) + 1
        session = session_scope(syntax, line, query.start, imports, sql_source)
        execution = 'database'
        if query.binding is None:
            execution = 'statement'
        elif database is None and session is not None:
            execution = 'session'
        params = dict(scope) | inferred.get(session, {})
        for local, kind in re.findall(r'(?m)^\s*\+?(\w+)\s*:\s*([^\n]+?)\s*(?:<-|=)', syntax[end:query.start]):
            params[local] = kind.strip()
        if execution == 'database' and database is None:
            contexts = []
            for param, kind in params.items():
                alias, _, member = kind.partition('.')
                if imports.get(alias) == controller and member in CONTEXT_DATABASE:
                    contexts.append(f'{alias}.{CONTEXT_DATABASE[member]}({param})')
            if len(contexts) != 1:
                raise ValueError(f'{where}: SQL needs one controller context or sql(database_expression)')
            database = contexts[0]
        record_fields = None
        record_args = []
        try:
            if query.record:
                constructor, record_fields = lookup_record(query.record)
                variables = [f'field_{index}' for index in range(len(record_fields))]
                build_record = ' => '.join([*variables, f'{constructor}{{{", ".join(variables)}}}'])
                record_args = [f'~{query.record}', f'~({build_record})']
            lowered, kind = generate_query(query, number, db, [hints(arg, params) for arg, _ in query.args], execution, record_fields)
            code.extend(lowered)
            if execution == 'session':
                inferred.setdefault(session, {})[query.binding] = kind.replace('Record', query.record) if query.record else kind
        except (RuntimeError, ValueError) as error:
            parameter = re.search(r'could not determine data type of parameter \$(\d+)', str(error))
            if parameter and 0 < int(parameter[1]) <= len(query.args):
                expression, offset = query.args[int(parameter[1]) - 1]
                where = location(path, source, offset)
                raise ValueError(f'{where}: ${{{expression}}}: {error}. Add an explicit SQL cast.') from error
            raise ValueError(f'{where}: {error}') from error
        expressions = [f'({expression})' for expression, _ in query.args]
        suffix = f'{name}.query_{number}'
        positions[suffix] = (where, [location(path, source, offset) for _, offset in query.args])
        arguments = [database, *expressions] if execution == 'database' else expressions
        replacement = f'{suffix}(' + ', '.join([*record_args, *arguments]) + ')'
        before = source[previous:query.start]
        if query.binding is not None:
            result_kind = f'{name}.result_{number}'
            if query.record:
                result_kind += f'(~{query.record})'
            before = before.rsplit('<-', 1)[0].rstrip(' \t') + f' : {result_kind} <- '
        output.append(before + replacement)
        output.append('\n' * max(0, source.count('\n', query.start, query.end) - replacement.count('\n')))
        previous = query.end
    output.append(source[previous:])
    if generated.exists():
        raise ValueError(f'{path}: internal SQL module conflicts with {generated.name}')
    generated.write_text('\n'.join(code))
    return ''.join(output), positions
