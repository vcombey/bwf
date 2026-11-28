"""PostgreSQL type names and codecs used by the inline SQL compiler."""
from dataclasses import dataclass
import json
import re

from sql_analysis import at, children, kind, query_tree, without_relabel


@dataclass
class Codec:
    kind: str
    decode: str
    constructor: str = ''
    type_name: str = ''
    element: 'Codec | None' = None

    def array(self, nullable=True):
        element = f'Maybe<&2, {self.kind}>' if nullable else self.kind
        return f'List<&2, {element}>'


SCALAR_CODECS = {
    16: ('Bool', 'boolean_cell'),
    20: ('Sql.Integer', 'integer_cell'),
    21: ('Sql.Integer', 'integer_cell'),
    23: ('Sql.Integer', 'integer_cell'),
    25: ('String', 'text_cell'),
    700: ('Sql.Decimal', 'decimal_cell'),
    701: ('Sql.Decimal', 'decimal_cell'),
    1042: ('String', 'text_cell'),
    1043: ('String', 'text_cell'),
    1082: ('Sql.Timestamp', 'timestamp_cell'),
    1114: ('Sql.Timestamp', 'timestamp_cell'),
    1184: ('Sql.Timestamp', 'timestamp_cell'),
    1700: ('Sql.Decimal', 'decimal_cell'),
    2950: ('Sql.Uuid', 'uuid_cell'),
}

WRAPPERS = {'Sql.Integer': 'Integer', 'Sql.Decimal': 'Decimal',
            'Sql.Uuid': 'Uuid', 'Sql.Timestamp': 'Timestamp', 'Sql.Bytes': 'Bytes'}


def quote(value):
    return json.dumps(value, ensure_ascii=False)


def identifier(name):
    return '"' + name.replace('"', '""') + '"'


class Catalog:
    def __init__(self, db):
        self.db = db
        self.types = {}
        self.keys = {}

    def codec(self, oid, nominal=None):
        if oid == 2950 and nominal:
            return Codec(f'Sql.Id<{quote(nominal)}>', f'Sql.id_cell({quote(nominal)}, CELL)', 'Id')
        if oid in SCALAR_CODECS:
            name, decoder = SCALAR_CODECS[oid]
            return Codec(name, f'Sql.{decoder}(CELL)', WRAPPERS.get(name, ''))
        if oid == 17:
            return Codec('Sql.Bytes', 'Sql.bytes_cell(CELL)', 'Bytes')
        if oid in (114, 3802):
            return Codec('Json.Json', 'Sql.json_cell(CELL)')
        if oid not in self.types:
            rows = self.db.execute(f"""
                select n.nspname, t.typname, t.typtype, t.typelem,
                       coalesce(e.typarray=t.oid and e.typdelim=',', false)
                from pg_catalog.pg_type t join pg_catalog.pg_namespace n on n.oid=t.typnamespace
                left join pg_catalog.pg_type e on e.oid=t.typelem where t.oid={int(oid)}
            """)
            if not rows:
                raise ValueError(f'Unsupported PostgreSQL type OID {oid}')
            self.types[oid] = rows[0]
        schema, name, type_kind, element, is_array = self.types[oid]
        sql_name = f'{identifier(schema)}.{identifier(name)}' if schema != 'pg_catalog' else ''
        if is_array == 't':
            item = self.codec(int(element), nominal)
            return Codec(item.array(), '', type_name=sql_name, element=item)
        if type_kind == 'e':
            label = f'{schema}.{name}'
            return Codec(f'Sql.Enum<{quote(label)}>', f'Sql.enum_cell({quote(label)}, CELL)', 'Enum', sql_name)
        raise ValueError(f'Unsupported PostgreSQL type OID {oid}')

    def key(self, table, column):
        index = int(table), int(column)
        if not all(index) or index[1] < 0:
            return None
        if index not in self.keys:
            rows = self.db.execute(f"""
                select distinct n.nspname, t.relname
                from pg_catalog.pg_constraint c
                join pg_catalog.pg_class t on t.oid=case when c.contype='f' then c.confrelid else c.conrelid end
                join pg_catalog.pg_namespace n on n.oid=t.relnamespace
                where c.conrelid={index[0]} and c.conkey=array[{index[1]}::smallint]
                  and c.contype in ('p', 'f') and c.convalidated
            """)
            self.keys[index] = (rows[0][1] if rows[0][0] == 'public'
                                else '.'.join(rows[0])) if len(rows) == 1 else None
        return self.keys[index]

    def parameter_keys(self, tree):
        hints = {}

        def assignment(parameter, var, query):
            parameter, var = without_relabel(parameter), without_relabel(var)
            if not kind(parameter, 'PARAM') or not kind(var, 'VAR') or var.get('varlevelsup') != '0':
                return
            if var.get('vartype') != '2950':
                return
            relation = at(children(query, 'rtable'), var.get('varno'))
            if not kind(relation, 'RANGETBLENTRY') or not relation.get('relid'):
                return
            name = self.key(relation.get('relid'), var.get('varattno'))
            if name:
                hints.setdefault(int(parameter.get('paramid')) - 1, set()).add(name)

        def visit(node, query):
            if isinstance(node, tuple):
                for child in node:
                    visit(child, query)
            if not hasattr(node, 'fields'):
                return
            if kind(node, 'QUERY'):
                query = node
                if node.get('commandType') in ('2', '3'):
                    relation = at(children(query, 'rtable'), query.get('resultRelation'))
                    if kind(relation, 'RANGETBLENTRY') and relation.get('relid'):
                        for target in children(query, 'targetList'):
                            expr = without_relabel(target.get('expr'))
                            if kind(expr, 'PARAM') and expr.get('paramtype') == '2950':
                                name = self.key(relation.get('relid'), target.get('resno'))
                                if name:
                                    hints.setdefault(int(expr.get('paramid')) - 1, set()).add(name)
            if node.kind in ('OPEXPR', 'SCALARARRAYOPEXPR', 'DISTINCTEXPR'):
                args = children(node, 'args')
                if len(args) == 2:
                    assignment(args[0], args[1], query)
                    assignment(args[1], args[0], query)
            for child in node.fields.values():
                visit(child, query)

        root = query_tree(tree)
        visit(root, root)
        return {parameter: next(iter(names)) for parameter, names in hints.items() if len(names) == 1}


def hints(expression, locals):
    expression = expression.strip()
    # These hints choose an encoder. Bend subsequently checks the whole expression.
    if expression in locals:
        return locals[expression]
    if expression.startswith(('Some{', 'None{')) or re.match(r'\{\s*.*:\s*Maybe<', expression):
        return 'Maybe<'
    if expression.startswith('['):
        return 'List<&2, Maybe<' if re.search(r'\b(Some|None)\s*\{', expression) else 'List<'
    if re.match(r'(?:\w+\.)?Uuid\s*\{', expression):
        return 'Sql.Uuid'
    return ''


def array_hint(hint):
    return hint.startswith('List<')


def nullable_hint(hint):
    return hint.startswith('Maybe<')


def nullable_elements(hint):
    return bool(re.search(r'\bList\s*<\s*(?:&2\s*,\s*)?Maybe\s*<', hint))
